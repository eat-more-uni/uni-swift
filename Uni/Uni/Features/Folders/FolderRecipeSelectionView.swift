import SwiftUI

enum FolderRecipeSelectionMode: Equatable {
    case add
    case edit
}

struct FolderRecipeSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedIDs: Set<UUID> = []
    @State private var searchText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var slot = UUID()

    let store: RecipeStore
    let folder: Folder
    let mode: FolderRecipeSelectionMode

    var body: some View {
        VStack(spacing: 0) {
            UniGrabBar()
                .padding(.top, UniSpace.s2)

            HStack(spacing: UniSpace.s3) {
                Text(mode == .add ? "Add to \(folder.name)" : "Edit \(folder.name)")
                    .uniText(UniFont.sheetTitle)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if mode == .edit, !filteredRecipes.isEmpty {
                    UniTextButton(selectionButtonTitle) { toggleAll() }
                        .disabled(isSaving)
                }
                UniIconButton("Close", systemImage: "xmark", size: .navigation) { dismiss() }
                    .disabled(isSaving)
            }
            .padding(.horizontal, UniSpace.s5)
            .frame(minHeight: 52)

            searchField
                .padding(.horizontal, UniSpace.s4)
                .padding(.bottom, UniSpace.s2)

            ScrollView {
                gallery
                KitchenPageFooter(
                    state: store.kitchenState(in: slot),
                    loadMore: { store.loadMoreKitchenRecipes(in: slot) },
                    retry: { store.retryKitchenQuery(in: slot) }
                )
            }
            .scrollBounceBehavior(.basedOnSize)
            .uniEmptyState(
                emptyState,
                when: isSettledEmpty
            )

            if !recipes.isEmpty || !selectedIDs.isEmpty {
                actionBar
            }
        }
        .background(UniColor.canvas)
        .task(id: searchText) { store.startKitchenQuery(query, in: slot) }
        .onDisappear { store.endKitchenQuery(in: slot) }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationBackground(UniColor.canvas)
        .overlay {
            if isSaving {
                ProgressView()
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .alert("Couldn’t Update Folder", isPresented: showsError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "The folder could not be updated.")
        }
    }

    private var query: KitchenQuery {
        KitchenQuery(status: .published, folderID: mode == .edit ? folder.id : nil, search: searchText)
    }

    private var recipes: [Recipe] {
        let loaded = store.kitchenRecipes(in: slot)
        return mode == .add ? loaded.filter { !$0.folderIDs.contains(folder.id) } : loaded
    }

    private var isSettledEmpty: Bool {
        guard let state = store.kitchenState(in: slot), case .ready = state.phase else { return false }
        return recipes.isEmpty && !state.hasNext
    }

    private var destinations: [Folder] {
        store.folders.filter { $0.id != folder.id }
    }

    private var filteredRecipes: [Recipe] {
        recipes
    }

    private var selectionButtonTitle: String {
        selectedIDs.isSuperset(of: Set(filteredRecipes.map(\.id))) ? "Deselect All" : "Select All"
    }

    private var gallery: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 140), spacing: UniSpace.s3)],
            spacing: UniSpace.s4
        ) {
            ForEach(filteredRecipes) { recipe in
                UniTileButton { toggle(recipe) } label: {
                    recipeTile(recipe)
                }
                .accessibilityAddTraits(selectedIDs.contains(recipe.id) ? .isSelected : [])
            }
        }
        .padding(UniSpace.s4)
    }

    private func recipeTile(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            RecipeCoverImage(
                path: recipe.coverPath,
                refreshID: store.coverRefreshID(for: recipe.id),
                contentMode: .fit,
                placeholderTitle: recipe.displayTitle,
                placeholderAspectRatio: FolderTileShape.landscape.aspectRatio
            )
            .aspectRatio(FolderTileShape.landscape.aspectRatio, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
            .overlay {
                RecipeSelectionAccessory(isSelected: selectedIDs.contains(recipe.id))
            }

            Text(recipe.displayTitle)
                .uniText(UniFont.label)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var searchField: some View {
        HStack(spacing: UniSpace.s2) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16))
                .foregroundStyle(UniColor.ink3)

            TextField("Search title, tag, or ingredient", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(UniColor.ink3)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, UniSpace.s2)
        .frame(height: 36)
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.md)
                .strokeBorder(UniColor.canvasInverse, lineWidth: 1)
        }
    }

    private var emptyState: UniEmptyState {
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            UniEmptyState(
                title: mode == .add ? "No recipes to add" : "Empty folder",
                systemImage: mode == .add ? "checkmark.circle" : "folder"
            )
        } else {
            UniEmptyState(title: "No matching recipes", systemImage: "magnifyingglass")
        }
    }

    private var actionBar: some View {
        HStack(spacing: UniSpace.s3) {
            if mode == .add {
                UniWideButton(addButtonTitle, tint: UniColor.selected) { Task { await add() } }
                    .disabled(selectedIDs.isEmpty || isSaving)
            } else {
                UniWideButton("Remove", tint: UniColor.destructive, style: .plain) {
                    Task { await remove() }
                }
                    .disabled(selectedIDs.isEmpty || isSaving)

                Menu {
                    ForEach(destinations) { destination in
                        Button(destination.name) { Task { await move(to: destination) } }
                    }
                } label: {
                    Label("Move", systemImage: "folder")
                        .font(UniFont.button.font)
                        .foregroundStyle(UniColor.white)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(UniColor.selected, in: Capsule())
                }
                .disabled(selectedIDs.isEmpty || destinations.isEmpty || isSaving)
            }
        }
        .padding(UniSpace.s4)
        .background(UniColor.canvas)
    }

    private var addButtonTitle: String {
        selectedIDs.isEmpty ? "Add recipes" : "Add \(selectedIDs.count) recipes"
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func toggle(_ recipe: Recipe) {
        if selectedIDs.contains(recipe.id) {
            selectedIDs.remove(recipe.id)
        } else {
            selectedIDs.insert(recipe.id)
        }
    }

    private func toggleAll() {
        let recipeIDs = Set(filteredRecipes.map(\.id))
        if selectedIDs.isSuperset(of: recipeIDs) {
            selectedIDs.subtract(recipeIDs)
        } else {
            selectedIDs.formUnion(recipeIDs)
        }
    }

    private func add() async {
        await perform {
            for recipeID in selectedIDs {
                try await store.setFolder(folder.id, for: recipeID, assigned: true)
            }
        }
    }

    private func remove() async {
        await perform {
            for recipeID in selectedIDs {
                try await store.setFolder(folder.id, for: recipeID, assigned: false)
            }
        }
    }

    private func move(to destination: Folder) async {
        let moving = selectedIDs.compactMap { store.loadedRecipe(id: $0) }
        await perform { try await store.move(moving, from: folder, to: destination) }
    }

    private func perform(_ operation: () async throws -> Void) async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await operation()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
