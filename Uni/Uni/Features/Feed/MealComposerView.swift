import ImageIO
import Observation
import PhotosUI
import Supabase
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor @Observable
final class MealFeedRefresh {
    var revision = UUID()
}

nonisolated struct MealComposerPresentation: Identifiable {
    let id: UUID
}

/// Presentation follows invitation status; the server independently checks it.
struct MealPostingButton: View {
    let iconOnly: Bool
    let action: (UUID) -> Void
    @State private var actorID: UUID?

    init(iconOnly: Bool = false, action: @escaping (UUID) -> Void) {
        self.iconOnly = iconOnly
        self.action = action
    }

    var body: some View {
        if SocialFeedAvailability.canShowPublisher {
            ZStack {
                Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                if let actorID {
                    Button { action(actorID) } label: {
                        if iconOnly {
                            Label("Post a Meal", systemImage: "camera").labelStyle(.iconOnly)
                        } else {
                            Label("Post a Meal", systemImage: "camera")
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("post-meal")
                }
            }
            .task {
                do {
                    let id = try await supabase.auth.session.user.id
                    let invited = try await SocialFeedClient.ownProfile() != nil
                    guard !Task.isCancelled else { return }
                    actorID = invited ? id : nil
                } catch {
                    if !Task.isCancelled { actorID = nil }
                }
            }
        }
    }
}

struct MealComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(MealFeedRefresh.self) private var feedRefresh: MealFeedRefresh?
    @State private var state: MealComposerState
    @State private var photoSelection: PhotosPickerItem?
    @State private var photoError: String?
    @State private var previewError: String?
    @State private var postError: String?
    @State private var recipeSheet: RecipeSheet?
    @State private var confirmsLeaving = false

    private enum RecipeSheet: String, Identifiable {
        case kitchen, create
        var id: Self { self }
    }

    private let store: RecipeStore?
    private let api: APIClient

    init(actorID: UUID, store: RecipeStore? = nil, sharedRecipe: SharedRecipe? = nil) {
        self.store = store
        api = APIClient(baseURL: Secrets.apiBaseURL, accessToken: {
            let session = try await supabase.auth.session
            guard session.user.id == actorID else { throw RecipeError.unauthorized }
            return session.accessToken
        })
        _state = State(initialValue: MealComposerState(shared: sharedRecipe.map { recipe in
            .shared(recipe.id, MealRecipePreview(title: recipe.title,
                                                ingredients: recipe.ingredients, instructions: recipe.instructions))
        }))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Meal photo") {
                    if let data = state.photo, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("Selected meal photo")
                    }
                    PhotosPicker(selection: photoBinding, matching: .images) {
                        Label(state.photo == nil ? "Choose Photo" : "Change Photo", systemImage: "photo")
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .disabled(!state.canEdit)
                    if state.photoTicket != nil { ProgressView("Preparing photo") }
                    if let photoError { feedback(photoError) }
                    TextField("Caption (optional)", text: $state.caption, axis: .vertical)
                        .disabled(!state.canEdit)
                    if state.caption.unicodeScalars.count > 500 { feedback("Use 500 characters or fewer.") }
                }

                Section("Recipe") {
                    if store != nil {
                        Button("Choose from Kitchen") { recipeSheet = .kitchen }
                            .frame(minHeight: 44, alignment: .leading)
                            .disabled(!state.canEdit)
                        Button("Create Recipe") { recipeSheet = .create }
                            .frame(minHeight: 44, alignment: .leading)
                            .disabled(!state.canEdit)
                    }
                    if state.previewTicket != nil { ProgressView("Loading public recipe preview") }
                    if let previewError {
                        feedback(previewError)
                        if let id = state.kitchenID {
                            Button("Reload Recipe Preview") { requestPreview(id) }
                                .disabled(!state.canEdit)
                        }
                    }
                    if let selected = state.recipe {
                        preview(selected.preview)
                    } else if state.previewTicket == nil, previewError == nil {
                        Text("Choose a recipe to post with this photo.").foregroundStyle(.secondary)
                    }
                }

                Section {
                    if let postError { feedback(postError) }
                    if !state.isBlocked {
                        Button(state.submission == nil ? "Post to Feed" : "Retry Same Post", action: submit)
                            .disabled(!state.canSubmit)
                            .frame(minHeight: 44, alignment: .leading)
                            .accessibilityIdentifier("confirm-meal-post")
                    }
                    if state.isSubmitting { ProgressView("Posting meal") }
                } footer: {
                    Text("Posting makes the photo, caption and the recipe shown here public. Kitchen notes, links and covers stay private.")
                }
            }
            .navigationTitle("Post a Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if state.hasUncertainResult { confirmsLeaving = true } else { dismiss() }
                    }
                    .disabled(state.isSubmitting)
                }
            }
            .confirmationDialog("Leave this post?", isPresented: $confirmsLeaving, titleVisibility: .visible) {
                Button("Leave", role: .destructive) { dismiss() }
                Button("Keep Open", role: .cancel) {}
            } message: {
                Text("The post may already be in Feed. Check there before starting another.")
            }
            .sheet(item: $recipeSheet) { sheet in
                if let store {
                    NavigationStack {
                        switch sheet {
                        case .kitchen:
                            kitchenPicker(store)
                        case .create:
                            RecipeEditorView(store: store, mealRecipe: .init(saved: requestPreview))
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(state.isSubmitting || state.hasUncertainResult)
        .task(id: state.photoTicket) {
            guard let ticket = state.photoTicket, let item = photoSelection else { return }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw MealPhotoError.invalid }
                let jpeg = try await MealPhotoPreparation.jpeg(data)
                try Task.checkCancellation()
                if state.finishPhotoLoad(ticket, data: jpeg) { photoSelection = nil }
            } catch {
                guard !Task.isCancelled, state.finishPhotoLoad(ticket, data: nil) else { return }
                photoSelection = nil
                photoError = "Couldn’t load this photo. Choose a photo between 1:2 and 2:1."
            }
        }
        .task(id: state.previewTicket) {
            guard let ticket = state.previewTicket, let id = state.kitchenID else { return }
            do {
                let fields = try await api.mealRecipePreview(id: id)
                try Task.checkCancellation()
                state.finishKitchenPreview(ticket, fields: fields)
            } catch {
                guard !Task.isCancelled, state.finishKitchenPreview(ticket, fields: nil) else { return }
                previewError = message(error, fallback: "Couldn’t load the public recipe preview. Try again.")
            }
        }
    }

    private var photoBinding: Binding<PhotosPickerItem?> {
        Binding(get: { photoSelection }, set: { item in
            guard item != nil, state.beginPhotoLoad() != nil else { return }
            photoSelection = item
            photoError = nil
            postError = nil
        })
    }

    private func kitchenPicker(_ store: RecipeStore) -> some View {
        List {
            let recipes = store.recipes.filter { $0.status == .published }
            if recipes.isEmpty {
                switch store.loadState {
                case .idle, .loading:
                    ProgressView("Loading Kitchen")
                case .offline, .failed:
                    Text("Couldn’t load Kitchen. Pull to refresh or try again.").foregroundStyle(.secondary)
                    Button("Try Again") { Task { await store.load() } }
                case .loaded:
                    Text("No finished Kitchen recipes. Save a complete recipe or use Create Recipe.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(recipes) { recipe in
                Button(recipe.title) {
                    requestPreview(recipe.id)
                    recipeSheet = nil
                }
                .frame(minHeight: 44, alignment: .leading)
            }
        }
        .navigationTitle("Choose from Kitchen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { recipeSheet = nil } }
        }
        .task {
            switch store.loadState {
            case .idle, .loading: await store.load()
            default: break
            }
        }
        .refreshable { await store.load() }
    }

    private func preview(_ recipe: MealRecipePreview) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("Public recipe preview").font(.subheadline).foregroundStyle(.secondary)
            Text(recipe.title).font(.headline)
            recipeLines("Ingredients", recipe.ingredients)
            recipeLines("Instructions", recipe.instructions)
        }
    }

    private func recipeLines(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s1) {
            Text(title).font(.subheadline.bold()).accessibilityAddTraits(.isHeader)
            ForEach(lines.indices, id: \.self) { index in Text(lines[index]) }
        }
    }

    private func feedback(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.circle").font(.footnote)
    }

    private func requestPreview(_ id: UUID) {
        guard state.beginKitchenPreview(id) != nil else { return }
        previewError = nil
        postError = nil
    }

    private func submit() {
        guard let request = state.beginSubmission() else { return }
        postError = nil
        Task {
            do {
                _ = try await api.publishMeal(request)
                state.finishSubmission(request.submissionID, outcome: .posted)
                feedRefresh?.revision = UUID()
                dismiss()
            } catch RecipeError.mealPublish(code: "meal_recipe_changed", message: _) {
                state.finishSubmission(request.submissionID, outcome: .recipeChanged)
                if let id = state.kitchenID { requestPreview(id) }
                postError = "The recipe changed. Review the new preview before tapping Post again."
            } catch {
                let outcome: MealComposerState.Outcome
                if case RecipeError.mealPublish(let code, _) = error {
                    outcome = switch code {
                    case "meal_photo", "meal_invalid": state.hasUncertainResult ? .unavailable : .rejected
                    case "meal_recipe_missing": .recipeMissing
                    case "meal_invite", "meal_disabled": .unavailable
                    default: .uncertain
                    }
                } else {
                    outcome = .uncertain
                }
                state.finishSubmission(request.submissionID, outcome: outcome)
                postError = message(error, fallback: "Couldn’t confirm the post. Try again with the same photo and recipe.")
            }
        }
    }

    private func message(_ error: Error, fallback: String) -> String {
        switch error {
        case RecipeError.mealPublish(_, let message): message
        case RecipeError.unauthorized: "Sign in with the account that started this post."
        default: fallback
        }
    }
}

private nonisolated enum MealPhotoError: Error { case invalid }

private nonisolated enum MealPhotoPreparation {
    @concurrent static func jpeg(_ data: Data) async throws -> Data {
        guard data.count <= 40 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1600,
              ] as CFDictionary),
              (0.5...2).contains(Double(image.width) / Double(image.height))
        else { throw MealPhotoError.invalid }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw MealPhotoError.invalid }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length <= 2 * 1024 * 1024 else { throw MealPhotoError.invalid }
        return output as Data
    }
}
