import Foundation
import Testing
@testable import Uni

private let account = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
private let token = UUID(uuidString: "00000000-0000-0000-0000-0000000000D1")!

private func peer(_ handle: String, _ state: SocialRelationshipState) -> SocialPeer {
    SocialPeer(
        id: UUID(), handle: handle, displayName: handle, avatarPath: nil,
        state: state, requestID: state == .none ? nil : token
    )
}

private final class FakeRelationships {
    var peers: [SocialPeer]
    var changeError: Error?
    var requestOutcome = SocialRelationshipState.outgoing
    var changes: [(SocialRelationshipAction, UUID?)] = []
    var pageSize = 24
    var listCalls: [(SocialConnectionKind, Int)] = []

    init(_ peers: [SocialPeer]) { self.peers = peers }

    var services: SocialRelationshipServices {
        .init(
            lookup: { _, handle in self.peers.first { $0.handle == handle } },
            change: { _, target, action, expected in
                self.changes.append((action, expected))
                if let error = self.changeError { throw error }
                let index = self.peers.firstIndex { $0.id == target }!
                switch action {
                case .request: self.peers[index].state = self.requestOutcome
                case .accept: self.peers[index].state = .friends
                default: self.peers[index].state = .none
                }
                return .init(state: self.peers[index].state, requestID: self.peers[index].requestID)
            },
            list: { _, kind, offset in
                self.listCalls.append((kind, offset))
                let state: SocialRelationshipState = kind == .incoming ? .incoming : kind == .friends ? .friends : .outgoing
                let all = self.peers.filter { $0.state == state }
                let end = min(offset + self.pageSize, all.count)
                return .init(
                    items: Array(all[offset..<end]),
                    incomingCount: self.peers.filter { $0.state == .incoming }.count,
                    nextOffset: end < all.count ? end : nil
                )
            }
        )
    }
}

@MainActor
struct SocialRelationshipsTests {
    @Test func exactHandleNormalizesAtSignAndReportsMisses() async {
        let fake = FakeRelationships([peer("ada", .none)])
        let model = SocialRelationships(account: account, services: fake.services)
        await model.search(handle: " @ada ")
        #expect(model.found?.handle == "ada")
        await model.search(handle: "missing")
        #expect(model.found == nil)
        #expect(model.message != nil)
    }

    @Test func crossedRequestStaysPendingUntilAccepted() async {
        let fake = FakeRelationships([peer("ada", .none)])
        fake.requestOutcome = .incoming
        let model = SocialRelationships(account: account, services: fake.services)
        await model.search(handle: "ada")
        await model.perform(.request, on: model.found!)
        #expect(model.found?.state == .incoming)
        #expect(model.incoming.map(\.handle) == ["ada"])
        #expect(model.friends.isEmpty)
    }

    @Test func badgeCountsOnlyIncomingAndClearsAfterAcceptOrDecline() async {
        let incoming = peer("ada", .incoming)
        let other = peer("bo", .incoming)
        let fake = FakeRelationships([incoming, other, peer("cy", .outgoing)])
        let model = SocialRelationships(account: account, services: fake.services)
        await model.refresh()
        #expect(model.incomingCount == 2)
        await model.perform(.accept, on: incoming)
        #expect(model.incomingCount == 1)
        #expect(model.friends.map(\.handle) == ["ada"])
        await model.perform(.decline, on: other)
        #expect(model.incomingCount == 0)
    }

    @Test func pendingRequestIsNotFriends() async {
        let ada = peer("ada", .none)
        let fake = FakeRelationships([ada])
        let model = SocialRelationships(account: account, services: fake.services)
        await model.search(handle: "ada")
        await model.perform(.request, on: ada)
        #expect(model.found?.state == .outgoing)
        #expect(model.friends.isEmpty)
    }

    @Test func actionsSendTheCurrentRequestToken() async {
        let ada = peer("ada", .incoming)
        let fake = FakeRelationships([ada])
        let model = SocialRelationships(account: account, services: fake.services)
        await model.perform(.accept, on: ada)
        #expect(fake.changes.first?.1 == token)
    }

    @Test func staleTransitionRefreshesInsteadOfRetrying() async {
        let ada = peer("ada", .incoming)
        let fake = FakeRelationships([ada])
        fake.changeError = SocialRelationshipError.stale
        let model = SocialRelationships(account: account, services: fake.services)
        await model.perform(.accept, on: ada)
        #expect(fake.changes.count == 1)
        #expect(model.incoming.count == 1)
        #expect(model.message != nil)
    }

    @Test func loadMoreAppendsEveryPageAndCountsMatchRows() async {
        let fake = FakeRelationships((0..<30).map { peer("f\($0)", .friends) } + (0..<26).map { peer("r\($0)", .incoming) })
        let model = SocialRelationships(account: account, services: fake.services)
        await model.refresh()
        #expect(model.friends.count == 24)
        #expect(model.friendsNextOffset == 24)
        #expect(model.incoming.count == 24)
        #expect(model.incomingCount == 26)
        await model.loadMore(.friends)
        await model.loadMore(.incoming)
        #expect(model.friends.map(\.handle) == (0..<30).map { "f\($0)" })
        #expect(model.friendsNextOffset == nil)
        #expect(model.incoming.count == 26)
        #expect(model.incoming.count == model.incomingCount)
        #expect(model.incomingNextOffset == nil)
        #expect(fake.listCalls.contains { $0.0 == .friends && $0.1 == 24 })
        await model.loadMore(.friends)
        #expect(fake.listCalls.filter { $0.0 == .friends && $0.1 == 24 }.count == 1)
    }

    @Test func refreshResetsToFirstPage() async {
        let fake = FakeRelationships((0..<30).map { peer("f\($0)", .friends) })
        let model = SocialRelationships(account: account, services: fake.services)
        await model.refresh()
        await model.loadMore(.friends)
        #expect(model.friends.count == 30)
        await model.refresh()
        #expect(model.friends.count == 24)
        #expect(model.friendsNextOffset == 24)
    }

    @Test func blockedPeerIsNeverListedAndHasNoActions() async {
        let blocked = peer("gone", .blocked)
        let fake = FakeRelationships([blocked, peer("ada", .friends)])
        let model = SocialRelationships(account: account, services: fake.services)
        await model.search(handle: "gone")
        #expect(model.found?.state == .blocked)
        await model.refresh()
        #expect(model.friends.map(\.handle) == ["ada"])
        #expect(model.incoming.isEmpty)
    }

    @Test func decodesLookupAndPage() throws {
        let json = """
        {"items":[{"id":"00000000-0000-0000-0000-0000000000A2","handle":"ada","display_name":"Ada",
        "avatar_path":null,"state":"incoming","request_id":"00000000-0000-0000-0000-0000000000D1"}],
        "incoming_count":3,"next_offset":null}
        """
        let page = try JSONDecoder().decode(SocialConnectionPage.self, from: Data(json.utf8))
        #expect(page.incomingCount == 3)
        #expect(page.items.first?.state == .incoming)
        #expect(page.items.first?.requestID == token)
    }
}

@Suite struct SocialProfileSegmentTests {
    @Test func recipesSegmentNeedsAPublishedRecipesLoader() {
        #expect(SocialProfileSegment.available(hasRecipes: false) == [.meals])
        #expect(SocialProfileSegment.available(hasRecipes: true) == [.meals, .recipes])
    }
}
