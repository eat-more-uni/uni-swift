import SwiftUI

enum FolderRecipeSelectionMode: Equatable {
    case add
    case edit
}

struct FolderRecipeSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedIDs: Set<UUID> = []
    @AppStorage(RecipeViewMode.storageKey) private var viewMode: RecipeViewMode = .gallery
    @State private var isSaving = false
    @State private var errorMessage: String?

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

                if mode == .edit, !recipes.isEmpty {
                    UniTextButton(selectionButtonTitle) { toggleAll() }
                        .disabled(isSaving)
                }
                UniIconButton("Close", systemImage: "xmark", size: .navigation) { dismiss() }
                    .disabled(isSaving)
            }
            .padding(.horizontal, UniSpace.s5)
            .frame(minHeight: 52)

            ScrollView {
                if viewMode == .gallery {
                    gallery
                } else {
                    list
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .uniEmptyState(
                UniEmptyState(
                    title: mode == .add ? "No recipes to add" : "Empty folder",
                    systemImage: mode == .add ? "checkmark.circle" : "folder"
                ),
                when: recipes.isEmpty
            )

            if !recipes.isEmpty {
                actionBar
            }
        }
        .background(UniColor.canvas)
        .presentationDetents([.medium, .large])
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
        LazyVStack(spacing: UniSpace.s2) {
            ForEach(recipes) { recipe in
                UniTileButton { toggle(recipe) } label: {
                    RecipeCardRow(recipe: recipe, coverRefreshID: store.coverRefreshID(for: recipe.id))
                        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
                        .overlay { selectionOutline(for: recipe) }
                }
                .accessibilityAddTraits(selectedIDs.contains(recipe.id) ? .isSelected : [])
            }
        }
        .padding(UniSpace.s4)
    }

    private var gallery: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 140), spacing: UniSpace.s3)],
            spacing: UniSpace.s4
        ) {
            ForEach(recipes) { recipe in
                UniTileButton { toggle(recipe) } label: {
                    RecipeCard(recipe: recipe, coverRefreshID: store.coverRefreshID(for: recipe.id))
                        .padding(UniSpace.s2)
                        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
                        .overlay { selectionOutline(for: recipe) }
                }
                .accessibilityAddTraits(selectedIDs.contains(recipe.id) ? .isSelected : [])
            }
        }
        .padding(UniSpace.s4)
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

    private func selectionOutline(for recipe: Recipe) -> some View {
        RoundedRectangle(cornerRadius: UniRadius.md)
            .strokeBorder(
                selectedIDs.contains(recipe.id) ? UniColor.selected : UniColor.hairline,
                lineWidth: selectedIDs.contains(recipe.id) ? 2 : 1
            )
            .allowsHitTesting(false)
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
        let moving = recipes.filter { selectedIDs.contains($0.id) }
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
