import ImageIO
import SwiftUI
import UIKit

struct SocialAccessBoundary<Content: View>: View {
    @Environment(\.eligibleSocialAccountID) private var socialAccountID
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let socialAccountID {
            content().id(socialAccountID)
        } else {
            UniScreen("Social unavailable", showsBack: true) { EmptyView() }
        }
    }
}

struct SocialMealFeedView: View {
    let cook: SocialCook?
    let kitchen: RecipeStore?
    @Environment(MealFeedRefresh.self) private var feedRefresh: MealFeedRefresh?
    @Environment(\.socialMealLoader) private var loadMeals
    @State private var composer: MealComposerPresentation?

    init(cook: SocialCook? = nil, kitchen: RecipeStore? = nil) {
        self.cook = cook
        self.kitchen = kitchen
    }

    var body: some View {
        UniScreen(cook?.displayName ?? "Feed", showsBack: cook != nil, trailing: {
            if cook == nil, kitchen != nil {
                MealPostingButton(iconOnly: true) { composer = .init(id: $0) }
            }
        }) {
            SocialRemote(load: { [cookID = cook?.id] in try await loadMeals(cookID) },
                         refreshID: feedRefresh?.revision) { meals in
                let sections = SocialFeedSection(meals: meals)
                ScrollView {
                    VStack(alignment: .leading, spacing: UniSpace.s6) {
                        if let cook {
                            Text("@\(cook.handle) · Meals")
                                .uniText(UniFont.label)
                                .foregroundStyle(UniColor.ink3)
                                .padding(.horizontal, UniSpace.s2)
                        }
                        if cook == nil {
                            gallery(sections.leadingMeals)
                            if !sections.recommendations.isEmpty {
                                recommendations(sections.recommendations)
                                gallery(sections.remainingMeals)
                            }
                        } else {
                            gallery(meals)
                        }
                    }
                    .padding(.horizontal, GalleryLayoutMetrics.bezel)
                    .padding(.vertical, UniSpace.s4)
                }
                .dockScrollTracking()
                .uniEmptyState(UniEmptyState(title: "No meals yet", systemImage: "photo.on.rectangle"), when: meals.isEmpty)
            }
            .id(cook?.id)
        }
        .sheet(item: $composer) { presentation in
            if let kitchen { MealComposerView(actorID: presentation.id, store: kitchen) }
        }
    }

    @ViewBuilder
    private func mealLink<Label: View>(_ meal: SocialMeal, @ViewBuilder label: () -> Label) -> some View {
        if let recipe = meal.recipe {
            NavigationLink { SharedRecipeView(summary: recipe) } label: { label() }
                .buttonStyle(.plain)
        } else {
            label()
        }
    }

    private func gallery(_ meals: [SocialMeal]) -> some View {
        MasonryLayout(fixedColumnCount: 2) {
            ForEach(meals) { meal in
                VStack(alignment: .leading, spacing: UniSpace.s1) {
                    mealLink(meal) {
                        VStack(alignment: .leading, spacing: UniSpace.s2) {
                            SocialMealPhoto(path: meal.photoPath, ratio: meal.photoRatio)
                            Text(meal.displayTitle)
                                .uniText(UniFont.label)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    if let caption = meal.caption, !caption.isEmpty {
                        Text(caption).uniText(UniFont.bodySmall)
                    }
                    if cook == nil {
                        NavigationLink {
                            SocialMealFeedView(cook: meal.cook)
                        } label: {
                            Text(meal.cook.displayName)
                                .uniText(UniFont.meta)
                                .foregroundStyle(UniColor.ink3)
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Meals by \(meal.cook.displayName)")
                    }
                }
            }
        }
    }

    private func recommendations(_ meals: [SocialMeal]) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            Text("Recipes to try")
                .uniText(UniFont.section)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: UniSpace.s2), count: 3),
                      alignment: .leading, spacing: UniSpace.s3) {
                ForEach(meals) { meal in
                    mealLink(meal) {
                        VStack(alignment: .leading, spacing: UniSpace.s1) {
                            SocialMealPhoto(path: meal.photoPath, ratio: 1)
                            Text(meal.displayTitle).uniText(UniFont.meta).lineLimit(2)
                        }
                    }
                }
            }
        }
        .padding(UniSpace.s3)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
    }
}

private struct SocialMealPhoto: View {
    let path: String
    let ratio: Double
    @Environment(\.socialPhotoLoader) private var loadPhoto
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(CGFloat(ratio), contentMode: .fit)
            .background(UniColor.surfaceWarm)
            .overlay {
                if let image {
                    GeometryReader { proxy in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(UniColor.ink3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
            .accessibilityHidden(true)
            .task(id: path) {
                image = nil
                guard let data = try? await loadPhoto(path),
                      !Task.isCancelled,
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceCreateThumbnailWithTransform: true,
                          kCGImageSourceThumbnailMaxPixelSize: 640,
                      ] as CFDictionary)
                else { return }
                image = UIImage(cgImage: thumbnail)
            }
    }
}

struct SavedSocialRecipesView: View {
    var body: some View {
        UniScreen("Saved", showsBack: true) {
            SocialRemote(load: SocialFeedClient.bookmarkedRecipes) { recipes in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: UniSpace.s2) {
                        ForEach(recipes) { recipe in
                            NavigationLink {
                                SharedRecipeView(summary: recipe)
                            } label: {
                                Label(recipe.title, systemImage: "bookmark")
                                    .uniText(UniFont.body)
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(UniSpace.s4)
                }
                .uniEmptyState(UniEmptyState(title: "No saved recipes", message: "Save a shared recipe from Feed."), when: recipes.isEmpty)
            }
        }
    }
}

struct OwnSocialMealsView: View {
    var body: some View {
        SocialRemote(load: SocialFeedClient.ownProfile, pendingTitle: "Meals") { cook in
            if let cook {
                SocialMealFeedView(cook: cook)
            } else {
                UniScreen("Meals", showsBack: true, empty: UniEmptyState(
                    title: "Social unavailable"
                )) { EmptyView() }
            }
        }
    }
}

struct SharedRecipeView: View {
    let summary: SharedRecipeSummary
    @Environment(\.sharedRecipeServices) private var services
    @State private var composer: MealComposerPresentation?

    init(summary: SharedRecipeSummary) { self.summary = summary }

    var body: some View {
        UniScreen(summary.title, showsBack: true) {
            SocialRemote(load: { try await services.recipe(summary.id) }) { recipe in
                ScrollView {
                    VStack(alignment: .leading, spacing: UniSpace.s5) {
                        Text(recipe.title).uniText(UniFont.title2).accessibilityAddTraits(.isHeader)
                        NavigationLink {
                            SocialMealFeedView(cook: recipe.cook)
                        } label: {
                            Text("By \(recipe.cook.displayName)").uniText(UniFont.body)
                        }
                        credit(recipe)
                        SharedRecipeActions(recipe: recipe)
                            .id(recipe.id)
                        if !recipe.isImported {
                            MealPostingButton { composer = .init(id: $0) }
                        }
                        lines("Ingredients", recipe.ingredients)
                        lines("Instructions", recipe.instructions)
                    }
                    .padding(UniSpace.s4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .sheet(item: $composer) { presentation in
                    MealComposerView(actorID: presentation.id, sharedRecipe: recipe)
                }
            }
            .id(summary.id)
        }
    }

    private func credit(_ recipe: SharedRecipe) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s1) {
            ForEach(recipe.creditLines, id: \.self) { line in
                Text(line).uniText(UniFont.meta).foregroundStyle(UniColor.ink3)
            }
            if let link = recipe.originalLink {
                Link("Original post", destination: link)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("original-post")
            }
        }
    }

    private func lines(_ title: String, _ entries: [String]) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text(title).uniText(UniFont.section).accessibilityAddTraits(.isHeader)
            ForEach(entries.indices, id: \.self) { index in
                Text(entries[index]).uniText(UniFont.body)
            }
        }
    }
}

private struct SharedRecipeActions: View {
    @Environment(RecipeStore.self) private var store
    @Environment(\.sharedRecipeServices) private var services
    let recipe: SharedRecipe
    @State private var importLink: String?
    @State private var isInvited = false
    @State private var saved: Bool?
    @State private var isSaving = false
    @State private var isChecking = false
    @State private var message: String?
    @State private var retry = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s1) {
            if let saved, !recipe.isImported {
                Button(saved ? "Remove from Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark") {
                    guard !isSaving, !isChecking else { return }
                    isSaving = true
                    Task {
                        defer { isSaving = false }
                        message = nil
                        do {
                            try await services.setBookmark(recipe.id, !saved)
                            self.saved = !saved
                        } catch {
                            message = "Couldn’t change Saved. Try again."
                        }
                    }
                }
                .disabled(isSaving || isChecking)
            }
            if let link = recipe.importItYourselfLink {
                Button("Import it yourself", systemImage: "square.and.arrow.down") {
                    importLink = link
                }
                .accessibilityIdentifier("import-it-yourself")
            }
            if isInvited, !recipe.isImported {
                NavigationLink {
                    RecipeEditorView(store: store, draft: recipe.makeKitchenDraft())
                } label: {
                    Label("Make a copy", systemImage: "plus.square.on.square")
                }
                .accessibilityHint("Opens an editable Kitchen draft without changing the original")
            }
            if let message {
                Text(message).uniText(UniFont.meta).foregroundStyle(UniColor.ink3)
                if saved == nil {
                    Button("Retry loading Saved") { retry = UUID() }
                        .disabled(isChecking)
                }
            }
        }
        .task(id: retry) { await loadBookmark() }
        .fullScreenCover(isPresented: Binding(get: { importLink != nil }, set: { if !$0 { importLink = nil } })) {
            RecipeImportView(store: store, initialURL: importLink, onClose: { importLink = nil }) { importLink = nil }
        }
    }

    private func loadBookmark() async {
        guard !isSaving, !Task.isCancelled else { return }
        isChecking = true
        defer { isChecking = false }
        message = nil
        do {
            let profile = try await services.ownProfile()
            guard !Task.isCancelled else { return }
            isInvited = profile != nil
            guard isInvited else { saved = nil; return }
            let current = try await services.isBookmarked(recipe.id)
            guard !Task.isCancelled else { return }
            saved = current
        } catch {
            guard !Task.isCancelled else { return }
            saved = nil
            message = "Couldn’t check Saved."
        }
    }
}

struct SocialRemote<Value: Sendable, Content: View>: View {
    let load: () async throws -> Value
    var pendingTitle: String? = nil
    var refreshID: UUID? = nil
    @ViewBuilder let content: (Value) -> Content
    @State private var result: Result<Value, Error>?
    @State private var loadingTicket: UUID?

    var body: some View {
        Group {
            switch result {
            case .success(let value):
                content(value)
            default:
                if let pendingTitle {
                    UniScreen(pendingTitle, showsBack: true) { pending }
                } else {
                    pending
                }
            }
        }
        .task(id: refreshID) { await reload(replacing: true) }
        .refreshable { await reload() }
    }

    @ViewBuilder private var pending: some View {
        if result == nil || loadingTicket != nil {
            ProgressView()
        } else {
            Color.clear.uniEmptyState(UniEmptyState(
                title: "Couldn’t load",
                message: "Check your connection and try again.",
                action: .init(title: "Try again") { Task { await reload() } }
            ), when: true)
        }
    }

    @MainActor private func reload(replacing: Bool = false) async {
        guard !Task.isCancelled, replacing || loadingTicket == nil else { return }
        let ticket = UUID()
        loadingTicket = ticket
        defer { if loadingTicket == ticket { loadingTicket = nil } }
        do {
            let value = try await load()
            guard !Task.isCancelled, loadingTicket == ticket else { return }
            result = .success(value)
        } catch {
            guard !Task.isCancelled, loadingTicket == ticket else { return }
            result = .failure(error)
        }
    }
}

struct SocialCookRecipesList: View {
    let cook: SocialCook
    let load: @MainActor (UUID) async throws -> [SharedRecipeSummary]

    var body: some View {
        SocialRemote(load: { [id = cook.id] in try await load(id) }) { recipes in
            VStack(alignment: .leading, spacing: UniSpace.s2) {
                Text("Recipes \(recipes.count)").uniText(UniFont.section)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("social-recipes-count")
                if recipes.isEmpty {
                    Text("No recipes shared with you yet.").uniText(UniFont.bodySmall)
                        .accessibilityIdentifier("social-recipes-empty")
                }
                ForEach(recipes) { recipe in
                    NavigationLink { SharedRecipeView(summary: recipe) } label: {
                        SocialProfileRow(title: recipe.title, icon: "book")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("social-recipe-\(recipe.id.uuidString)")
                }
            }
        }
        .frame(minHeight: 120)
    }
}
