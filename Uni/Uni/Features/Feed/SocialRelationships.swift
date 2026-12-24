import Foundation
import Observation
import SwiftUI

nonisolated enum SocialRelationshipState: String, Decodable, Sendable {
    case none, outgoing, incoming, friends, blocked
}

nonisolated enum SocialRelationshipAction: String, Sendable {
    case request, cancel, accept, decline, remove
}

nonisolated enum SocialConnectionKind: String, Sendable {
    case incoming, outgoing, friends
}

nonisolated struct SocialRelationship: Decodable, Equatable, Sendable {
    let state: SocialRelationshipState
    let requestID: UUID?

    enum CodingKeys: String, CodingKey {
        case state
        case requestID = "request_id"
    }
}

nonisolated struct SocialPeer: Decodable, Equatable, Identifiable, Sendable {
    let id: UUID
    let handle: String
    let displayName: String
    let avatarPath: String?
    var state: SocialRelationshipState
    var requestID: UUID?

    var cook: SocialCook { .init(id: id, handle: handle, displayName: displayName) }

    enum CodingKeys: String, CodingKey {
        case id, handle, state
        case displayName = "display_name"
        case avatarPath = "avatar_path"
        case requestID = "request_id"
    }
}

nonisolated struct SocialConnectionPage: Decodable, Equatable, Sendable {
    let items: [SocialPeer]
    let incomingCount: Int
    let nextOffset: Int?

    enum CodingKeys: String, CodingKey {
        case items
        case incomingCount = "incoming_count"
        case nextOffset = "next_offset"
    }
}

nonisolated enum SocialRelationshipError: Error, Equatable {
    case stale, unavailable, rateLimited
}

struct SocialRelationshipServices {
    let lookup: (UUID, String) async throws -> SocialPeer?
    let change: (UUID, UUID, SocialRelationshipAction, UUID?) async throws -> SocialRelationship
    let list: (UUID, SocialConnectionKind, Int) async throws -> SocialConnectionPage
}

extension EnvironmentValues {
    @Entry var socialRelationshipServices: SocialRelationshipServices = .live
}

@Observable
final class SocialRelationships {
    let account: UUID
    private let services: SocialRelationshipServices
    private(set) var incoming: [SocialPeer] = []
    private(set) var friends: [SocialPeer] = []
    private(set) var incomingCount = 0
    private(set) var incomingNextOffset: Int?
    private(set) var friendsNextOffset: Int?
    private(set) var isPaging = false
    let loadAvatar: (String) async throws -> Data
    private(set) var found: SocialPeer?
    private(set) var settled: [UUID: SocialPeer] = [:]
    private(set) var message: String?
    private(set) var isWorking = false
    private var searchID = UUID()
    private var pageEpoch = UUID()

    init(
        account: UUID,
        services: SocialRelationshipServices,
        loadAvatar: @escaping (String) async throws -> Data = { _ in throw SocialRelationshipError.unavailable }
    ) {
        self.account = account
        self.services = services
        self.loadAvatar = loadAvatar
    }

    func refresh() async {
        do {
            let incomingPage = try await services.list(account, .incoming, 0)
            let friendPage = try await services.list(account, .friends, 0)
            pageEpoch = UUID()
            incoming = incomingPage.items
            incomingCount = incomingPage.incomingCount
            incomingNextOffset = incomingPage.nextOffset
            friends = friendPage.items
            friendsNextOffset = friendPage.nextOffset
        } catch {
            message = Self.text(for: error)
        }
    }

    func loadMore(_ kind: SocialConnectionKind) async {
        let offset = kind == .incoming ? incomingNextOffset : friendsNextOffset
        guard let offset, !isPaging else { return }
        isPaging = true
        let epoch = pageEpoch
        defer { isPaging = false }
        do {
            let page = try await services.list(account, kind, offset)
            guard epoch == pageEpoch else { return }
            if kind == .incoming {
                incoming = Self.appending(page.items, to: incoming)
                incomingNextOffset = page.nextOffset
                incomingCount = page.incomingCount
            } else {
                friends = Self.appending(page.items, to: friends)
                friendsNextOffset = page.nextOffset
            }
        } catch {
            guard epoch == pageEpoch else { return }
            message = Self.text(for: error)
        }
    }

    private static func appending(_ page: [SocialPeer], to current: [SocialPeer]) -> [SocialPeer] {
        let known = Set(current.map(\.id))
        return current + page.filter { !known.contains($0.id) }
    }

    func search(handle: String) async {
        let query = handle.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        let id = UUID()
        searchID = id
        found = nil
        message = nil
        guard !query.isEmpty else { return }
        do {
            let peer = try await services.lookup(account, query)
            guard searchID == id else { return }
            found = peer
            if peer == nil { message = "No cook with that exact handle." }
        } catch {
            guard searchID == id else { return }
            message = Self.text(for: error)
        }
    }

    func clearSearch() {
        searchID = UUID()
        found = nil
        message = nil
    }

    func perform(_ action: SocialRelationshipAction, on peer: SocialPeer) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        message = nil
        do {
            let result = try await services.change(account, peer.id, action, peer.requestID)
            var updated = peer
            updated.state = result.state
            updated.requestID = result.requestID
            settled[peer.id] = updated
            if found?.id == peer.id {
                found?.state = result.state
                found?.requestID = result.requestID
            }
            await refresh()
        } catch {
            message = Self.text(for: error)
            if error as? SocialRelationshipError == .stale {
                if found?.id == peer.id { found = nil }
                await refresh()
            }
        }
    }

    private static func text(for error: Error) -> String {
        switch error as? SocialRelationshipError {
        case .stale: "That request changed. Review the latest state."
        case .unavailable: "That cook isn’t available."
        case .rateLimited: "Too many tries. Try again later."
        case nil: "Couldn’t reach Uni. Try again."
        }
    }
}
