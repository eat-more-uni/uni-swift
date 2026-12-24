import Foundation
import Testing
@testable import Uni

private let account = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
private let inviter = SocialInviter(handle: "cook", displayName: "Cook")

private final class FakeInvites {
    var previewResult: SocialInviter? = inviter
    var previewError: Error?
    var redeemResult = SocialInviteOutcome(state: .outgoing, handle: "cook")
    var redeemError: Error?
    var createError: Error?
    var previews = 0
    var redemptions = 0

    var services: SocialInviteServices {
        .init(
            create: { _ in
                if let error = self.createError { throw error }
                return SocialInviteLink(token: "abc-DEF_123", expiresAt: Date(timeIntervalSince1970: 1))
            },
            preview: { _, _ in
                self.previews += 1
                if let error = self.previewError { throw error }
                return self.previewResult
            },
            redeem: { _, _ in
                self.redemptions += 1
                if let error = self.redeemError { throw error }
                return self.redeemResult
            }
        )
    }
}

@MainActor
struct SocialInvitesTests {
    @Test func opening_a_link_only_previews_and_spends_nothing() async {
        let fake = FakeInvites()
        let acceptance = SocialInviteAcceptance(account: account, token: "abc", services: fake.services)
        await acceptance.load()
        #expect(acceptance.phase == .ready(inviter))
        #expect(fake.previews == 1)
        #expect(fake.redemptions == 0)
    }

    @Test func accepting_by_an_unverified_recipient_ends_pending() async {
        let fake = FakeInvites()
        let acceptance = SocialInviteAcceptance(account: account, token: "abc", services: fake.services)
        await acceptance.load()
        await acceptance.accept()
        #expect(acceptance.phase == .requested(handle: "cook"))
        #expect(fake.redemptions == 1)
        await acceptance.accept()
        #expect(fake.redemptions == 1)
    }

    @Test func existing_friends_are_told_so() async {
        let fake = FakeInvites()
        fake.redeemResult = SocialInviteOutcome(state: .friends, handle: "cook")
        let acceptance = SocialInviteAcceptance(account: account, token: "abc", services: fake.services)
        await acceptance.load()
        await acceptance.accept()
        #expect(acceptance.phase == .alreadyFriends(handle: "cook"))
    }

    @Test func expired_spent_blocked_or_self_links_show_unavailable() async {
        let fake = FakeInvites()
        fake.previewResult = nil
        let acceptance = SocialInviteAcceptance(account: account, token: "abc", services: fake.services)
        await acceptance.load()
        #expect(acceptance.phase == .unavailable)
        await acceptance.accept()
        #expect(fake.redemptions == 0)
    }

    @Test func a_link_spent_between_preview_and_accept_shows_unavailable() async {
        let fake = FakeInvites()
        fake.redeemError = SocialRelationshipError.unavailable
        let acceptance = SocialInviteAcceptance(account: account, token: "abc", services: fake.services)
        await acceptance.load()
        await acceptance.accept()
        #expect(acceptance.phase == .unavailable)
    }

    @Test func a_network_failure_can_retry_the_same_step() async {
        let fake = FakeInvites()
        fake.redeemError = URLError(.notConnectedToInternet)
        let acceptance = SocialInviteAcceptance(account: account, token: "abc", services: fake.services)
        await acceptance.load()
        await acceptance.accept()
        #expect(acceptance.phase == .failed(inviter))
        fake.redeemError = nil
        await acceptance.accept()
        #expect(acceptance.phase == .requested(handle: "cook"))
    }

    @Test func a_failed_preview_spends_nothing() async {
        let fake = FakeInvites()
        fake.previewError = URLError(.timedOut)
        let acceptance = SocialInviteAcceptance(account: account, token: "abc", services: fake.services)
        await acceptance.load()
        #expect(acceptance.phase == .failed(nil))
        await acceptance.accept()
        #expect(fake.redemptions == 0)
    }

    @Test func the_sender_issues_a_uni_link_without_contact_data() async {
        let fake = FakeInvites()
        let sender = SocialInviteSender(account: account, services: fake.services)
        await sender.create()
        #expect(sender.link?.url == URL(string: "uni://invite/abc-DEF_123"))
        let inbox = SocialInviteInbox()
        inbox.receive(sender.link!.url)
        #expect(inbox.pendingToken == "abc-DEF_123")
    }

    @Test func the_sender_reports_the_open_invite_limit() async {
        let fake = FakeInvites()
        fake.createError = SocialRelationshipError.rateLimited
        let sender = SocialInviteSender(account: account, services: fake.services)
        await sender.create()
        #expect(sender.link == nil)
        #expect(sender.message?.contains("too many open invites") == true)
    }
}
