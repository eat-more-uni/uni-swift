import SwiftUI

enum FolderRecipeSelectionMode: Equatable {
    case add
    case edit
}

struct FolderRecipeSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedIDs: Set<UUID> = []
    @State private var viewMode: RecipeViewMode = .list
    @State private var isSaving = false
    @State private var errorMessage: String?

    let store: RecipeStore
    let folder: Folder
    let mode: FolderRecipeSelectionMode

    var body: some View {
        NavigationStack {
            Group {
                if recipes.isEmpty {
                    ContentUnavailableView(
                        mode == .add ? "No recipes to add" : "Empty folder",
                        systemImage: mode == .add ? "checkmark.circle" : "folder"
                    )
                } else {
                    ScrollView {
                        if viewMode == .gallery {
                            gallery
                        } else {
                            list
                        }
                    }
                }
            }
            .navigationTitle(mode == .add ? "Add to \(folder.name)" : "Edit \(folder.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                UniToolbarItem(placement: .cancellationAction) {
                    UniCloseButton("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                UniToolbarItem(placement: .primaryAction) {
                    HStack(spacing: UniSpace.s3) {
                        if mode == .edit, !recipes.isEmpty {
                            UniTextButton(selectionButtonTitle) { toggleAll() }
                                .disabled(isSaving)
                        }
                        RecipeViewToggle(mode: $viewMode)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !recipes.isEmpty {
                    actionBar
                }
            }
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
    }

    private var recipes: [Recipe] {
        let published = store.recipes.filter { $0.status == .published }
        if mode == .add {
            return published.filter { !$0.folderIDs.contains(folder.id) }
        }
        return FolderPreview.members(of: folder, in: store.recipes)
    }

    private var destinations: [Folder] {
        store.folders.filter { $0.id != folder.id }
    }

    private var selectionButtonTitle: String {
        selectedIDs.count == recipes.count ? "Deselect All" : "Select All"
    }

    private var list: some View {
        LazyVStack(spacing: 0) {
            ForEach(recipes) { recipe in
                Button { toggle(recipe) } label: {
                    HStack(spacing: UniSpace.s3) {
                        selectionMark(for: recipe)
                        RecipeCoverImage(
                            path: recipe.coverPath,
                            refreshID: store.coverRefreshID(for: recipe.id)
                        )
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: UniRadius.sm))
                        Text(recipe.displayTitle)
                            .foregroundStyle(UniColor.ink1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, UniSpace.s4)
                    .padding(.vertical, UniSpace.s2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 96)
            }
        }
    }

    private var gallery: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 140), spacing: UniSpace.s3)],
            spacing: UniSpace.s4
        ) {
            ForEach(recipes) { recipe in
                Button { toggle(recipe) } label: {
                    VStack(alignment: .leading, spacing: UniSpace.s2) {
                        RecipeCoverImage(
                            path: recipe.coverPath,
                            refreshID: store.coverRefreshID(for: recipe.id),
                            placeholderTitle: recipe.displayTitle
                        )
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
                        HStack {
                            Text(recipe.displayTitle)
                                .uniText(UniFont.label)
                                .lineLimit(2)
                            Spacer(minLength: UniSpace.s1)
                            selectionMark(for: recipe)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(UniSpace.s4)
    }

    private var actionBar: some View {
        HStack(spacing: UniSpace.s3) {
            if mode == .add {
                Button(addButtonTitle) { Task { await add() } }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                    .disabled(selectedIDs.isEmpty || isSaving)
            } else {
                Button("Remove", role: .destructive) { Task { await remove() } }
                    .buttonStyle(.bordered)
                    .disabled(selectedIDs.isEmpty || isSaving)

                Menu {
                    ForEach(destinations) { destination in
                        Button(destination.name) { Task { await move(to: destination) } }
                    }
                } label: {
                    Label("Move", systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedIDs.isEmpty || destinations.isEmpty || isSaving)
            }
        }
        .padding(UniSpace.s4)
        .background(.bar)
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

    private func selectionMark(for recipe: Recipe) -> some View {
        Image(systemName: selectedIDs.contains(recipe.id) ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(selectedIDs.contains(recipe.id) ? UniColor.teal : UniColor.gray)
    }

    private func toggle(_ recipe: Recipe) {
        if selectedIDs.contains(recipe.id) {
            selectedIDs.remove(recipe.id)
        } else {
            selectedIDs.insert(recipe.id)
        }
    }

    private func toggleAll() {
        if selectedIDs.count == recipes.count {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(recipes.map(\.id))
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
        await perform {
            for recipeID in selectedIDs {
                try await store.setFolder(destination.id, for: recipeID, assigned: true)
                try await store.setFolder(folder.id, for: recipeID, assigned: false)
            }
        }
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
