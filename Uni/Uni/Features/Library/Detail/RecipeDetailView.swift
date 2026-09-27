import PhotosUI
import SwiftUI

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var recipe: Recipe
    @State private var isLoading = true
    @State private var isDeleting = false
    @State private var isChangingCover = false
    @State private var showsDeleteConfirmation = false
    @State private var showsRemoveCoverConfirmation = false
    @State private var showsFolders = false
    @State private var showsPhotoPicker = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var errorTitle = "Recipe Error"
    @State private var errorMessage: String?
    @State private var isRevealed: Bool

    let store: RecipeStore
    private let revealsAfterZoom: Bool

    /// - Parameter revealsAfterZoom: holds everything but the cover back until
    ///   a zoom transition has carried the cover into place, then brings the
    ///   rest of the recipe in.
    init(store: RecipeStore, recipe: Recipe, revealsAfterZoom: Bool = false) {
        self.store = store
        self.revealsAfterZoom = revealsAfterZoom
        _recipe = State(initialValue: recipe)
        _isRevealed = State(initialValue: !revealsAfterZoom)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    hero(topInset: deviceTopSafeAreaInset)

                    if isLoading {
                        ProgressView("Loading recipe")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, UniSpace.s8)
                            .opacity(isRevealed ? 1 : 0)
                    } else {
                        VStack(alignment: .leading, spacing: UniSpace.s6) {
                            header
                            folderChips
                            ingredients
                            instructions
                            notes
                        }
                        .padding(UniSpace.s4)
                        .opacity(isRevealed ? 1 : 0)
                        .offset(y: isRevealed ? 0 : UniSpace.s8)
                    }
                }
            }

            Group {
                topFade(topInset: deviceTopSafeAreaInset)
                floatingControls(topInset: deviceTopSafeAreaInset)
            }
            .opacity(isRevealed ? 1 : 0)
        }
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
        .task {
            guard !isRevealed else { return }
            try? await Task.sleep(for: UniMotion.zoomSettle)
            withAnimation(UniMotion.unfold) { isRevealed = true }
        }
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
        .dockScrollTracking()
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

    private func hero(topInset: CGFloat) -> some View {
        return RecipeCoverImage(
            path: recipe.coverPath,
            refreshID: store.coverRefreshID(for: recipe.id),
            contentMode: .fit,
            placeholderTitle: recipe.displayTitle
        )
        .containerRelativeFrame(.horizontal) { length, _ in
            GalleryLayoutMetrics.contentWidth(for: length)
        }
        .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
        .padding(.horizontal, GalleryLayoutMetrics.bezel)
        .padding(.top, detailTopMargin(for: topInset))
        .padding(.bottom, UniSpace.s3)
    }

    private func detailTopMargin(for topInset: CGFloat) -> CGFloat {
        topInset + 10
    }

    private func topFade(topInset: CGFloat) -> some View {
        LinearGradient(
            colors: [
                UniColor.canvas.opacity(0.72),
                UniColor.canvas.opacity(0.36),
                UniColor.canvas.opacity(0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: detailTopMargin(for: topInset))
        .allowsHitTesting(false)
    }

    private var deviceTopSafeAreaInset: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.top ?? 0
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(recipe.status == .draft ? "Draft" : "Published")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(statusColor.opacity(0.15), in: Capsule())
                .foregroundStyle(statusColor)

            Text(recipe.displayTitle)
                .font(.largeTitle.bold())

            if let sourceURL = recipe.sourceURL.flatMap(URL.init(string:)) {
                Link(destination: sourceURL) {
                    Label(sourceLabel(for: sourceURL), systemImage: "arrow.up.right.square")
                }
            }
        }
    }

    private var folderChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Folders")
                .font(.headline)
            if selectedFolders.isEmpty {
                folderChip("Unfiled")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(selectedFolders) { folder in
                            folderChip(folder.name)
                        }
                    }
                }
            }
        }
    }

    private var ingredients: some View {
        numberedSection("Ingredients", values: recipe.ingredients.map(ingredientText))
    }

    private var instructions: some View {
        numberedSection("Instructions", values: recipe.instructions.map(\.text))
    }

    @ViewBuilder
    private var notes: some View {
        if let notes = recipe.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
           !notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes")
                    .font(.title2.bold())
                Text(notes)
            }
        }
    }

    private func numberedSection(_ title: String, values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())

            if values.isEmpty {
                Text("None")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, alignment: .trailing)
                        Text(value)
                    }
                }
            }
        }
    }

    private func floatingControls(topInset: CGFloat) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.uniPressable)
            .uniFloatingGlass(in: Circle())
            .accessibilityLabel("Back")

            Spacer()

            Button { showsFolders = true } label: {
                Image(systemName: selectedFolders.contains { $0.permanentKind == .saved }
                    ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.uniPressable)
            .uniFloatingGlass(in: Circle())
            .accessibilityLabel("Add to folder")
            .disabled(isDeleting || isChangingCover)

            Menu {
                recipeActions
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.uniPressable)
            .uniFloatingGlass(in: Circle())
            .accessibilityLabel("Recipe actions")
            .disabled(isDeleting || isChangingCover)
        }
        .foregroundStyle(UniColor.ink1)
        .padding(.horizontal, UniSpace.s3)
        .padding(.top, detailTopMargin(for: topInset) + 10)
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

    private var statusColor: Color {
        recipe.status == .draft ? .orange : .green
    }

    private var progressLabel: String {
        if isDeleting { return "Deleting recipe" }
        if isChangingCover { return "Updating cover image" }
        return "Loading recipe"
    }

    private var selectedFolders: [Folder] {
        store.folders.filter { recipe.folderIDs.contains($0.id) }
    }

    private func folderChip(_ name: String) -> some View {
        Label(name, systemImage: "folder")
            .font(.subheadline)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary, in: Capsule())
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func sourceLabel(for url: URL) -> String {
        recipe.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? url.host()
            ?? "View source"
    }

    private func ingredientText(_ ingredient: Ingredient) -> String {
        [ingredient.quantity, ingredient.unit, ingredient.text]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
            .joined(separator: " ")
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        do {
            recipe = try await store.recipe(id: recipe.id)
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
            dismiss()
        } catch {
            errorTitle = "Couldn’t Delete Recipe"
            errorMessage = error.localizedDescription
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
