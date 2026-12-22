import Foundation
import Testing
@testable import Uni

private let accountA = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
private let accountB = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
private let profileID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!
private let rules = SocialRules(version: 3, communityRules: "Fixture rules", terms: "Fixture terms")

private func profile(_ defaults: SocialAudienceDefaults = .firstEnrollment) -> SocialMemberProfile {
    SocialMemberProfile(
        id: profileID, handle: "fixture_cook", displayName: "Fixture Cook", avatarPath: nil,
        recipeAudienceDefault: defaults.recipe, mealAudienceDefault: defaults.meal
    )
}

private final class FakeServer {
    var state = SocialMembershipState.needsEnrollment(version: 3, existing: nil)
    var enrollFailures: [Error] = []
    var stageCalls = 0
    var enrollCalls = 0
    var savedDefaults: [SocialAudienceDefaults] = []

    var services: SocialMembershipServices {
        .init(
            load: { _ in self.state },
            rules: { $0 == 3 ? rules : nil },
            stageAvatar: { _, _ in self.stageCalls += 1; return "staged.jpg" },
            downloadAvatar: { _, _ in Data() },
            enroll: { _, _, _, _ in
                self.enrollCalls += 1
                if !self.enrollFailures.isEmpty { throw self.enrollFailures.removeFirst() }
                self.state = .eligible(profile())
                return profileID
            },
            setDefaults: { _, defaults in self.savedDefaults.append(defaults) }
        )
    }
}

private func prepared(_ server: FakeServer) async -> SocialMembership {
    let membership = SocialMembership(services: server.services)
    membership.transition(to: accountA)
    await membership.refresh(account: accountA)
    membership.openEnrollment()
    return membership
}

struct SocialMembershipTests {
    @Test func first_enrollment_defaults_are_public_for_recipes_and_meals() {
        #expect(SocialAudienceDefaults.firstEnrollment == .init(recipe: .public, meal: .public))
    }

    @Test func opening_enrollment_does_not_enroll_or_become_eligible() async {
        let server = FakeServer()
        let membership = await prepared(server)
        #expect(membership.draft != nil)
        #expect(membership.eligibleAccountID == nil)
        #expect(server.enrollCalls == 0)
    }

    @Test func accepting_enrolls_once_and_becomes_eligible_with_public_defaults() async {
        let server = FakeServer()
        let membership = await prepared(server)
        membership.draft?.name = "Fixture Cook"
        #expect(await membership.accept(rules))
        #expect(membership.eligibleAccountID == accountA)
        #expect(membership.profile?.defaults == .firstEnrollment)
        #expect(server.enrollCalls == 1)
        #expect(server.savedDefaults.isEmpty)
    }

    @Test func handle_collision_returns_to_identity_and_keeps_draft() async {
        let server = FakeServer()
        server.enrollFailures = [SocialMembershipError.handleTaken]
        let membership = await prepared(server)
        membership.draft?.name = "Fixture Cook"
        membership.draft?.step = .rules
        #expect(await membership.accept(rules) == false)
        #expect(membership.draft?.step == .identity)
        #expect(membership.draft?.handleError != nil)
        #expect(membership.draft?.name == "Fixture Cook")
        #expect(membership.eligibleAccountID == nil)
    }

    @Test func failed_save_retry_reuses_staged_avatar() async {
        let server = FakeServer()
        server.enrollFailures = [SocialMembershipError.unavailable]
        let membership = await prepared(server)
        membership.draft?.name = "Fixture Cook"
        membership.draft?.avatar = Data([1, 2, 3])
        #expect(await membership.accept(rules) == false)
        #expect(membership.draft?.error != nil)
        #expect(membership.draft?.stagedAvatarPath == "staged.jpg")
        #expect(await membership.accept(rules))
        #expect(server.stageCalls == 1)
        #expect(server.enrollCalls == 2)
        #expect(membership.profile?.defaults == .firstEnrollment)
    }

    @Test func skipping_the_photo_stages_nothing() async {
        let server = FakeServer()
        let membership = await prepared(server)
        membership.draft?.name = "Fixture Cook"
        #expect(await membership.accept(rules))
        #expect(server.stageCalls == 0)
    }

    @Test func declining_rules_keeps_the_account_ineligible() async {
        let server = FakeServer()
        let membership = await prepared(server)
        membership.suspend()
        #expect(membership.eligibleAccountID == nil)
        #expect(server.enrollCalls == 0)
    }

    @Test func changed_rules_version_refuses_acceptance_of_stale_rules() async {
        let server = FakeServer()
        let membership = await prepared(server)
        membership.draft?.name = "Fixture Cook"
        server.state = .needsEnrollment(version: 4, existing: nil)
        await membership.refresh(account: accountA)
        #expect(membership.enrollmentRules == nil)
        #expect(await membership.accept(rules) == false)
        #expect(server.enrollCalls == 0)
    }

    @Test func switching_accounts_clears_state_and_draft() async {
        let server = FakeServer()
        let membership = await prepared(server)
        membership.transition(to: accountB)
        #expect(membership.draft == nil)
        #expect(membership.profile == nil)
        #expect(membership.eligibleAccountID == nil)
        #expect(membership.offeredEnrollment == false)
    }

    @Test func saving_defaults_persists_selection_without_touching_anything_else() async throws {
        let server = FakeServer()
        server.state = .eligible(profile())
        let membership = SocialMembership(services: server.services)
        membership.transition(to: accountA)
        await membership.refresh(account: accountA)
        let chosen = SocialAudienceDefaults(recipe: .private, meal: .friends)
        try await membership.saveDefaults(chosen)
        #expect(membership.profile?.defaults == chosen)
        #expect(server.savedDefaults == [chosen])
        #expect(server.enrollCalls == 0)
    }

    @Test func returning_cook_with_existing_identity_starts_at_rules() {
        let draft = SocialEnrollmentDraft(existing: .init(handle: "fixture_cook", displayName: "Fixture Cook"))
        #expect(draft.step == .rules)
        #expect(draft.identity?.handle == "fixture_cook")
    }

    @Test func handle_suggestion_is_derived_from_the_name() {
        let draft = SocialEnrollmentDraft(existing: nil)
        draft.name = "Fixture Cook"
        #expect(draft.suggestedHandle == "fixture_cook")
        draft.name = "!"
        #expect(draft.suggestedHandle == "uni_cook")
    }

    @Test func invite_survives_until_cleared_and_rejects_malformed_urls() {
        let inbox = SocialInviteInbox()
        inbox.receive(URL(string: "https://example.com/invite/abc")!)
        #expect(inbox.pendingURL == nil)
        let url = URL(string: "uni://invite/abc-DEF_123")!
        inbox.receive(url)
        #expect(inbox.pendingURL == url)
        inbox.clear(url)
        #expect(inbox.pendingURL == nil)
    }

    @Test func repeating_the_same_account_transition_keeps_the_draft() async {
        let server = FakeServer()
        let membership = await prepared(server)
        membership.draft?.name = "Fixture Cook"
        membership.draft?.avatar = Data([1])
        membership.transition(to: accountA)
        #expect(membership.draft?.name == "Fixture Cook")
        #expect(membership.draft?.avatar == Data([1]))
    }

    @Test func leaving_to_nil_clears_the_draft_and_eligibility() async {
        let server = FakeServer()
        let membership = await prepared(server)
        membership.draft?.name = "Fixture Cook"
        membership.transition(to: nil)
        #expect(membership.draft == nil)
        #expect(membership.eligibleAccountID == nil)
    }

    @Test func enrollment_never_saves_defaults_or_publishes() async {
        let server = FakeServer()
        let membership = await prepared(server)
        membership.draft?.name = "Fixture Cook"
        _ = await membership.accept(rules)
        #expect(server.savedDefaults.isEmpty)
        #expect(membership.profile?.defaults == SocialAudienceDefaults(recipe: .public, meal: .public))
    }
}
