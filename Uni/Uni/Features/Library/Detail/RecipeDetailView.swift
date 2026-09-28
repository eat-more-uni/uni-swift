import PhotosUI
import SwiftUI

/// Layout the cover zoom needs before a recipe has laid itself out.
enum RecipeDetailMetrics {
    /// Space between the top safe area and the cover.
    static let heroTopMargin: CGFloat = 10
    /// A guess at the title, source and folders under the cover.
    static let estimatedSummaryHeight: CGFloat = 140

    /// Where the cover's top sits: clear of the status bar, measured from the
    /// device rather than the view so it holds while the recipe zooms.
    static var heroTop: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let safeTop = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.top ?? 0
        return safeTop + heroTopMargin
    }
}

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeRecipe) private var closeRecipe
    @Environment(CoverZoomCoordinator.self) private var coverZoom: CoverZoomCoordinator?
    @State private var recipe: Recipe
    @State private var showsDetails: Bool
    @State private var isDeleting = false
    @State private var isChangingCover = false
    @State private var showsDeleteConfirmation = false
    @State private var showsRemoveCoverConfirmation = false
    @State private var showsFolders = false
    @State private var showsPhotoPicker = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var errorTitle = "Recipe Error"
    @State private var errorMessage: String?

    let store: RecipeStore

    /// Opens with what the store already has, so a recipe seen before shows
    /// in full at once and only refreshes behind the scenes.
    init(store: RecipeStore, recipe: Recipe) {
        self.store = store
        let cached = store.cachedRecipe(id: recipe.id)
        _recipe = State(initialValue: cached ?? recipe)
        _showsDetails = State(initialValue: cached != nil)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                RecipeDetailContent(
                    recipe: recipe,
                    store: store,
                    showsDetails: showsDetails,
                    reportsLayout: true
                )
            }

            Group {
                topFade
                floatingControls
            }
            .opacity(isMoving ? 0 : 1)
            .animation(.smooth(duration: 0.2), value: isMoving)
        }
        .coordinateSpace(.named(RecipeDetailContent.space))
        .ignoresSafeArea(edges: .top)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .overlay {
            if isDeleting || isChangingCover {
                ProgressView(progressLabel)
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .task { await load() }
        .onAppear { coverZoom?.setDetailOnTop(true, for: recipe.id) }
        .onDisappear { coverZoom?.setDetailOnTop(false, for: recipe.id) }
        .photosPicker(
            isPresented: $showsPhotoPicker,
            selection: $selectedPhoto,
            matching: .images
        )
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await uploadCover(from: item) }
        }
        .confirmationDialog(
            "Delete \(recipe.displayTitle)?",
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Recipe", role: .destructive) {
                Task { await deleteRecipe() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This also deletes its ingredients and instructions. This cannot be undone.")
        }
        .confirmationDialog(
            "Remove cover image?",
            isPresented: $showsRemoveCoverConfirmation,
            titleVisibility: .visible
        ) {
            Button("Remove Cover Image", role: .destructive) {
                Task { await removeCover() }
            }
            Button("Cancel", role: .cancel) {}
        }
        // A recipe opened from its cover drops the dock as part of the zoom.
        .hidesDock(closeRecipe == nil)
        .uniCanvasBackground()
        .sheet(isPresented: $showsFolders) {
            FolderAssignmentView(
                store: store,
                recipeID: recipe.id,
                selectedFolderIDs: recipe.folderIDs
            ) { recipe.folderIDs = Array($0) }
        }
        .alert(errorTitle, isPresented: showsError) {
            Button("Reload") { Task { await load() } }
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "The recipe could not be deleted.")
        }
    }

    /// Hides the floating controls while the recipe zooms in or out.
    private var isMoving: Bool {
        coverZoom?.movingRecipeID == recipe.id
    }

    private var topFade: some View {
        LinearGradient(
            colors: [
                UniColor.canvas.opacity(0.72),
                UniColor.canvas.opacity(0.36),
                UniColor.canvas.opacity(0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: RecipeDetailMetrics.heroTop)
        .allowsHitTesting(false)
    }

    private var floatingControls: some View {
        HStack {
            UniGlassButton("Back", systemImage: "chevron.left") { close() }

            Spacer()

            UniGlassButton("Add to folder", systemImage: isSaved ? "bookmark.fill" : "bookmark") {
                showsFolders = true
            }
            .disabled(isDeleting || isChangingCover)

            UniGlassMenu("Recipe actions", systemImage: "ellipsis") {
                recipeActions
            }
            .disabled(isDeleting || isChangingCover)
        }
        .padding(.horizontal, UniSpace.s3)
        .padding(.top, RecipeDetailMetrics.heroTop + 10)
    }

    @ViewBuilder
    private var recipeActions: some View {
        NavigationLink {
            RecipeEditorView(store: store, recipe: recipe) {
                Task { await load() }
            }
        } label: {
            Label("Edit recipe", systemImage: "pencil")
        }

        Button { showsPhotoPicker = true } label: {
            Label(
                recipe.coverPath == nil ? "Add Cover Image" : "Replace Cover Image",
                systemImage: "photo.badge.plus"
            )
        }

        if recipe.coverPath != nil {
            Button(role: .destructive) {
                showsRemoveCoverConfirmation = true
            } label: {
                Label("Remove Cover Image", systemImage: "photo.badge.minus")
            }
        }

        Divider()

        Button(role: .destructive) {
            showsDeleteConfirmation = true
        } label: {
            Label("Delete recipe", systemImage: "trash")
        }
    }

    private var isSaved: Bool {
        store.folders.contains { recipe.folderIDs.contains($0.id) && $0.permanentKind == .saved }
    }

    private var progressLabel: String {
        if isDeleting { return "Deleting recipe" }
        if isChangingCover { return "Updating cover image" }
        return "Loading recipe"
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    /// Closes back to the gallery the way the recipe came in.
    private func close() {
        if let closeRecipe {
            closeRecipe()
        } else {
            dismiss()
        }
    }

    private func load() async {
        do {
            recipe = try await store.recipe(id: recipe.id)
            showsDetails = true
            errorMessage = nil
        } catch {
            errorTitle = "Couldn’t Load Recipe"
            errorMessage = error.localizedDescription
        }
    }

    private func uploadCover(from item: PhotosPickerItem) async {
        defer { selectedPhoto = nil }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw CoverError.notImage
            }
            let jpeg = try CoverUpload.prepare(
                data: data,
                contentTypes: item.supportedContentTypes
            )
            isChangingCover = true
            defer { isChangingCover = false }
            recipe.coverPath = try await store.uploadCover(jpeg, for: recipe)
        } catch {
            errorTitle = "Couldn’t Update Cover Image"
            errorMessage = error.localizedDescription
        }
    }

    private func removeCover() async {
        isChangingCover = true
        defer { isChangingCover = false }

        do {
            try await store.removeCover(from: recipe)
            recipe.coverPath = nil
        } catch {
            errorTitle = "Couldn’t Remove Cover Image"
            errorMessage = error.localizedDescription
        }
    }

    private func deleteRecipe() async {
        isDeleting = true
        errorMessage = nil
        defer { isDeleting = false }

        do {
            try await store.delete(recipe)
            coverZoom?.recipeWasDeleted(recipe.id)
            close()
        } catch {
            errorTitle = "Couldn’t Delete Recipe"
            errorMessage = error.localizedDescription
        }
    }
}
