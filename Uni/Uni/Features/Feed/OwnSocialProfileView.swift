import SwiftUI

struct OwnSocialProfileView: View {
    let membership: SocialMembership
    @Environment(\.socialRelationshipServices) private var relationshipServices

    private func loadAvatar(_ path: String) async throws -> Data {
        guard let account = membership.eligibleAccountID else { throw SocialMembershipError.unavailable }
        return try await membership.services.downloadAvatar(account, path)
    }

    var body: some View {
        SocialAccessBoundary {
            if let account = membership.eligibleAccountID, let profile = membership.profile {
                UniScreen("Cook profile", showsBack: true) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: UniSpace.s5) {
                            SocialProfileHeader(
                                name: profile.displayName, handle: profile.handle, avatarPath: profile.avatarPath,
                                loadAvatar: loadAvatar
                            )
                            SocialProfileSegments(cook: profile.cook)
                            SocialFriendsHost(account: account, services: relationshipServices, loadAvatar: loadAvatar)
                            NavigationLink {
                                SocialAccessBoundary {
                                    SocialAudienceSettings(membership: membership, defaults: profile.defaults)
                                }
                            } label: {
                                SocialProfileRow(title: "Settings", icon: "gearshape")
                            }
                            .accessibilityIdentifier("social-settings")
                        }
                        .buttonStyle(.plain)
                        .padding(UniSpace.s4)
                    }
                }
            }
        }
    }
}

struct SocialRemoteAvatar: View {
    let name: String
    let path: String?
    let load: (String) async throws -> Data
    @State private var image: UIImage?

    var body: some View {
        SocialAvatar(name: name, image: image)
            .task(id: path) {
                image = nil
                guard let path, let data = try? await load(path), !Task.isCancelled else { return }
                image = UIImage(data: data)
            }
    }
}

struct SocialProfileHeader: View {
    let name: String
    let handle: String
    let avatarPath: String?
    let loadAvatar: (String) async throws -> Data

    var body: some View {
        HStack(spacing: UniSpace.s4) {
            SocialRemoteAvatar(name: name, path: avatarPath, load: loadAvatar)
            VStack(alignment: .leading, spacing: UniSpace.s1) {
                Text(name).uniText(UniFont.section).accessibilityAddTraits(.isHeader)
                Text("@\(handle)").uniText(UniFont.bodySmall)
            }
        }
    }
}

nonisolated enum SocialProfileSegment: String, Hashable {
    case meals = "Meals", recipes = "Recipes"

    static func available(hasRecipes: Bool) -> [Self] {
        hasRecipes ? [.meals, .recipes] : [.meals]
    }
}

struct SocialProfileSegments: View {
    let cook: SocialCook
    @Environment(\.socialCookRecipesLoader) private var loadRecipes
    @State private var segment = SocialProfileSegment.meals

    var body: some View {
        let options = SocialProfileSegment.available(hasRecipes: loadRecipes != nil)
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            if options.count > 1 {
                UniSegmentedPicker(options: options, selection: $segment, title: { $0.rawValue })
                    .accessibilityIdentifier("social-cook-segments")
            }
            switch segment {
            case .meals:
                NavigationLink {
                    SocialAccessBoundary { SocialMealFeedView(cook: cook) }
                } label: {
                    SocialProfileRow(title: "Meals", icon: "photo.on.rectangle")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("social-cook-meals")
            case .recipes:
                if let loadRecipes {
                    SocialCookRecipesList(cook: cook, load: loadRecipes)
                }
            }
        }
    }
}

struct SocialProfileRow: View {
    let title: String
    let icon: String

    var body: some View {
        Label(title, systemImage: icon)
            .uniText(UniFont.body)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(.horizontal, UniSpace.s4)
            .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
    }
}

private struct SocialAudienceSettings: View {
    let membership: SocialMembership
    @State var defaults: SocialAudienceDefaults
    @State private var message: String?
    @State private var saveFailed = false

    var body: some View {
        UniScreen("Social settings", showsBack: true) {
            Form {
                Section {
                    Picker("New original recipes", selection: $defaults.recipe) {
                        ForEach(RecipeAudienceDefault.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("social-recipe-default")
                    Picker("Meal posts", selection: $defaults.meal) {
                        ForEach(MealAudienceDefault.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("social-meal-default")
                } header: {
                    Text("Audience defaults")
                } footer: {
                    Text("Public means signed-in Uni cooks. These choices apply only to future items. Nothing already in your Kitchen or on your profile changes.")
                }
                .onChange(of: defaults) { message = nil }
                Section {
                    Button("Save defaults") { Task { await save() } }
                        .disabled(membership.isSaving || (!saveFailed && defaults == membership.profile?.defaults))
                        .accessibilityIdentifier("social-defaults-save")
                    if membership.isSaving { ProgressView("Saving defaults") }
                    if let message {
                        Text(message).foregroundStyle(saveFailed ? UniColor.destructive : UniColor.ink1)
                            .accessibilityIdentifier("social-defaults-result")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .disabled(membership.isSaving)
        }
    }

    private func save() async {
        message = nil
        do {
            try await membership.saveDefaults(defaults)
            saveFailed = false
            message = "Defaults saved."
        } catch {
            saveFailed = true
            message = "Couldn’t confirm your defaults. Try again."
        }
    }
}

struct SocialProfileEntry: View {
    let membership: SocialMembership
    @State private var presentsEnrollment = false

    var body: some View {
        if membership.eligibleAccountID != nil {
            NavigationLink {
                OwnSocialProfileView(membership: membership)
            } label: {
                SocialProfileRow(title: "Uni Social", icon: "person.crop.circle")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("social-profile-entry")
        } else if membership.enrollmentRules != nil {
            Button {
                membership.openEnrollment()
                presentsEnrollment = true
            } label: {
                SocialProfileRow(title: "Join Uni Social", icon: "person.crop.circle.badge.plus")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("social-join-entry")
            .sheet(isPresented: $presentsEnrollment) {
                if let draft = membership.draft, let rules = membership.enrollmentRules {
                    SocialEnrollmentView(
                        membership: membership, draft: draft, rules: rules,
                        close: { presentsEnrollment = false },
                        finish: { presentsEnrollment = false }
                    )
                }
            }
        }
    }
}
