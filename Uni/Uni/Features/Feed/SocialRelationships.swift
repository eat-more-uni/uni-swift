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
    private(set) var found: SocialPeer?
    private(set) var settled: [UUID: SocialPeer] = [:]
    private(set) var message: String?
    private(set) var isWorking = false
    private var searchID = UUID()

    init(account: UUID, services: SocialRelationshipServices) {
        self.account = account
        self.services = services
    }

    func refresh() async {
        do {
            let incomingPage = try await services.list(account, .incoming, 0)
            let friendPage = try await services.list(account, .friends, 0)
            incoming = incomingPage.items
            incomingCount = incomingPage.incomingCount
            friends = friendPage.items
        } catch {
            message = Self.text(for: error)
        }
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
