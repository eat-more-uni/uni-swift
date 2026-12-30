#if DEBUG && targetEnvironment(simulator)
import Foundation
import SwiftUI

@MainActor
final class SocialMembershipFixture {
    enum Scenario: String {
        case new, returning, member, expiringMember = "expiring-member", taggedImport = "tagged-import", hiddenRecipe = "hidden-recipe"
    }

    static let current: SocialMembershipFixture? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--social-fixture") else { return nil }
        guard arguments.indices.contains(flag + 1),
              let scenario = Scenario(rawValue: arguments[flag + 1])
        else { fatalError("Expected --social-fixture new|returning|member|expiring-member|tagged-import|hidden-recipe") }
        return SocialMembershipFixture(scenario: scenario)
    }()

    static let inviteURL: URL? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--social-fixture-invite"),
              arguments.indices.contains(flag + 1) else { return nil }
        return URL(string: arguments[flag + 1])
    }()

    static let account = UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!
    static let takenHandle = "taken_cook"
    static let flakyName = "Flaky Cook"

    let scenario: Scenario
    private var profile: SocialMemberProfile?
    private var failedOnce = false
    private(set) var enrollCalls = 0

    private init(scenario: Scenario) {
        self.scenario = scenario
        if scenario == .member || scenario == .expiringMember || scenario == .taggedImport || scenario == .hiddenRecipe {
            profile = Self.profile(handle: "member_cook", name: "Member Cook", defaults: .firstEnrollment)
        }
    }

    private static func profile(handle: String, name: String, defaults: SocialAudienceDefaults) -> SocialMemberProfile {
        SocialMemberProfile(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000b1")!,
            handle: handle, displayName: name, avatarPath: nil,
            recipeAudienceDefault: defaults.recipe, mealAudienceDefault: defaults.meal
        )
    }

    private var existing: SocialIdentity? {
        scenario == .returning ? SocialIdentity(handle: "returning_cook", displayName: "Returning Cook") : nil
    }

    lazy var membershipServices = SocialMembershipServices(
        load: { [unowned self] _ in
            if let profile { return .eligible(profile) }
            return .needsEnrollment(version: 1, existing: existing)
        },
        rules: { version in
            SocialRules(
                version: version,
                communityRules: "Fixture community rules. Synthetic text, not approved legal copy.",
                terms: "Fixture terms of use. Synthetic text, not approved legal copy."
            )
        },
        stageAvatar: { _, _ in throw SocialMembershipError.unavailable },
        downloadAvatar: { _, _ in throw SocialMembershipError.unavailable },
        enroll: { [unowned self] _, identity, _, _ in
            enrollCalls += 1
            if identity.handle == Self.takenHandle { throw SocialMembershipError.handleTaken }
            if identity.displayName == Self.flakyName, !failedOnce {
                failedOnce = true
                throw SocialMembershipError.unavailable
            }
            let created = Self.profile(handle: identity.handle, name: identity.displayName, defaults: .firstEnrollment)
            profile = created
            return created.id
        },
        setDefaults: { [unowned self] _, defaults in
            profile?.defaults = defaults
        }
    )

    let relationshipFixture = SocialRelationshipFixture()

    let services = MainTabServices(
        nextImport: { nil }, savedRecipe: { nil }, clearSavedRecipe: {},
        removeImport: { _ in }, userID: { nil }, profilePhoto: { nil }
    )

    private(set) lazy var store = PRImportFixture.seededStore()

    private static let taggedCook = SocialCook(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000c1")!, handle: "soup_cook", displayName: "Soup Cook"
    )
    private static let taggedRecipeID = UUID(uuidString: "00000000-0000-0000-0000-0000000000e1")!

    var mealLoader: @MainActor (UUID?) async throws -> [SocialMeal] {
        switch scenario {
        case .taggedImport: return { _ in Self.taggedMeals }
        case .hiddenRecipe: return { _ in Self.hiddenMeals }
        default: return relationshipFixture.mealLoader
        }
    }

    private static var hiddenMeals: [SocialMeal] {
        let cook = "\"cook\": {\"id\": \"\(taggedCook.id.uuidString)\", \"handle\": \"soup_cook\", \"display_name\": \"Soup Cook\"}"
        let json = """
        [{"id": "00000000-0000-0000-0000-0000000000f2", "caption": null, "photo_path": "fixture/unavailable.jpg", "photo_ratio": 1, \(cook)},
         {"id": "00000000-0000-0000-0000-0000000000f3", "caption": null, "photo_path": "fixture/title-only.jpg", "photo_ratio": 1, \(cook)}]
        """
        let labels = """
        [{"meal_id": "00000000-0000-0000-0000-0000000000f2", "state": "unavailable", "recipe_id": null, "title": null},
         {"meal_id": "00000000-0000-0000-0000-0000000000f3", "state": "title_only", "recipe_id": null, "title": "Disclosed stew"}]
        """
        let decoder = JSONDecoder()
        guard let meals = try? decoder.decode([SocialMeal].self, from: Data(json.utf8)),
              let decodedLabels = try? decoder.decode([SocialMealRecipeLabel].self, from: Data(labels.utf8))
        else { return [] }
        return SocialMeal.resolve(meals, labels: decodedLabels)
    }

    private static var taggedMeals: [SocialMeal] {
        [SocialMeal(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000f1")!, caption: nil,
            photoPath: "fixture/tagged.jpg", photoRatio: 1, cook: taggedCook,
            recipe: SharedRecipeSummary(id: taggedRecipeID, title: "Tagged import soup")
        )]
    }

    var recipeServices: SharedRecipeServices {
        SharedRecipeServices(
            recipe: { id in
                let json = """
                {"id": "\(id.uuidString)", "title": "Tagged import soup", "ingredients": ["2 leeks"],
                 "instructions": ["Simmer the leeks."], "origin": "import", "source_name": "Example Kitchen",
                 "source_url": "https://www.example.invalid/soup",
                 "cook": {"id": "\(Self.taggedCook.id.uuidString)", "handle": "soup_cook", "display_name": "Soup Cook"}}
                """
                return try JSONDecoder().decode(SharedRecipe.self, from: Data(json.utf8))
            },
            ownProfile: { Self.taggedCook },
            isBookmarked: { _ in false },
            setBookmark: { _, _ in throw SocialMembershipError.unavailable }
        )
    }
}

struct SocialMembershipFixtureRoot: View {
    let fixture: SocialMembershipFixture
    @Environment(\.scenePhase) private var scenePhase
    @State private var membership: SocialMembership
    @State private var account: UUID? = SocialMembershipFixture.account
    @State private var invites = SocialInviteInbox()

    init(fixture: SocialMembershipFixture) {
        self.fixture = fixture
        _membership = State(initialValue: SocialMembership(services: fixture.membershipServices))
    }

    var body: some View {
        MainTabView(store: fixture.store, services: fixture.services)
            .environment(\.eligibleSocialAccountID, membership.eligibleAccountID)
            .environment(\.socialMembership, membership)
            .environment(\.socialMealLoader, fixture.mealLoader)
            .environment(\.sharedRecipeServices, fixture.recipeServices)
            .environment(\.socialPhotoLoader) { _ in throw SocialRelationshipError.unavailable }
            .environment(\.socialCookRecipesLoader, fixture.relationshipFixture.recipesLoader)
            .environment(\.socialRelationshipServices, fixture.relationshipFixture.services)
            .modifier(SocialInvitePresenter(invites: invites, account: account, eligibleAccount: membership.eligibleAccountID))
            .environment(\.socialInviteServices, fixture.relationshipFixture.inviteServices)
            .task { if let url = SocialMembershipFixture.inviteURL { invites.receive(url) } }
            .task(id: account) { [account] in
                membership.transition(to: account)
                guard let account else { return }
                await membership.monitor(account: account)
            }
            .onChange(of: scenePhase) { _, phase in
                if fixture.scenario == .expiringMember, phase == .background {
                    account = nil
                }
            }
    }
}
#endif
