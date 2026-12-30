#if DEBUG && targetEnvironment(simulator)
import Foundation

@MainActor
final class SocialRelationshipFixture {
    private var peers: [String: SocialPeer]

    init() {
        func peer(_ handle: String, _ name: String, _ state: SocialRelationshipState, _ n: Int) -> SocialPeer {
            SocialPeer(
                id: UUID(uuidString: "00000000-0000-0000-0000-00000000c\(String(format: "%03d", n))")!,
                handle: handle, displayName: name, avatarPath: nil, state: state,
                requestID: state == .none ? nil : UUID(uuidString: "00000000-0000-0000-0000-00000000d\(String(format: "%03d", n))")
            )
        }
        peers = [
            "friend_cook": peer("friend_cook", "Friend Cook", .friends, 1),
            "crossed_cook": peer("crossed_cook", "Crossed Cook", .incoming, 2),
            "pending_cook": peer("pending_cook", "Pending Cook", .incoming, 3),
            "new_cook": peer("new_cook", "New Cook", .none, 4),
            "private_cook": peer("private_cook", "Private Cook", .none, 5),
            "blocked_cook": peer("blocked_cook", "Blocked Cook", .blocked, 6),
        ]
    }

    static let pairedRecipe = SharedRecipeSummary(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000e001")!, title: "Fixture Tomato Pasta"
    )

    var mealLoader: @MainActor (UUID?) async throws -> [SocialMeal] {
        { [unowned self] cookID in
            guard let cook = peers.values.first(where: { $0.id == cookID && $0.state == .friends })?.cook else { return [] }
            return (1...2).map { n in
                SocialMeal(
                    id: UUID(uuidString: "00000000-0000-0000-0000-00000000f00\(n)")!, caption: nil,
                    photoPath: "fixture/\(n).jpg", photoRatio: 1, cook: cook, recipe: Self.pairedRecipe
                )
            }
        }
    }

    var recipesLoader: @MainActor (UUID) async throws -> [SharedRecipeSummary] {
        { [unowned self] cookID in
            peers.values.contains { $0.id == cookID && $0.state == .friends } ? [Self.pairedRecipe] : []
        }
    }

    var inviteServices: SocialInviteServices {
        SocialInviteServices(
            create: { _ in SocialInviteLink(token: "fixture-invite-token", expiresAt: Date(timeIntervalSince1970: 4_000_000_000)) },
            preview: { _, token in
                token == "fixture-invite-token" ? SocialInviter(handle: "friend_cook", displayName: "Friend Cook") : nil
            },
            redeem: { _, token in
                guard token == "fixture-invite-token" else { throw SocialRelationshipError.unavailable }
                return SocialInviteOutcome(state: .outgoing, handle: "friend_cook")
            }
        )
    }

    var services: SocialRelationshipServices {
        SocialRelationshipServices(
            lookup: { [unowned self] _, handle in
                peers[handle.lowercased()]
            },
            change: { [unowned self] _, target, action, token in
                guard let key = peers.first(where: { $0.value.id == target })?.key,
                      var peer = peers[key] else { throw SocialRelationshipError.unavailable }
                if action != .request, peer.requestID != token { throw SocialRelationshipError.stale }
                switch (action, peer.state) {
                case (.request, .none):
                    peer.state = .outgoing
                    peer.requestID = UUID()
                case (.request, .incoming): break
                case (.cancel, .outgoing), (.decline, .incoming), (.remove, .friends):
                    peer.state = .none
                    peer.requestID = nil
                case (.accept, .incoming):
                    peer.state = .friends
                default: throw SocialRelationshipError.stale
                }
                peers[key] = peer
                return SocialRelationship(state: peer.state, requestID: peer.requestID)
            },
            list: { [unowned self] _, kind, _ in
                let wanted: SocialRelationshipState = kind == .incoming ? .incoming : kind == .friends ? .friends : .outgoing
                let all = peers.values.sorted { $0.id.uuidString < $1.id.uuidString }
                let incoming = all.filter { $0.state == .incoming }.count
                return SocialConnectionPage(items: all.filter { $0.state == wanted }, incomingCount: incoming, nextOffset: nil)
            }
        )
    }
}
#endif
