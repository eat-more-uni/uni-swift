import SwiftUI

struct FolderDetailView: View {
    @Environment(UniDockOverride.self) private var dockOverride: UniDockOverride?
    @AppStorage private var storedViewMode: String
    @State private var addSheet: FolderRecipeSelectionMode?
    @State private var isEditing = false
    @State private var selectedIDs: Set<Recipe.ID> = []
    @State private var draftName = ""
    @State private var filing: FolderFiling?
    @State private var showsTrashOptions = false
    @State private var isWorking = false
    @State private var errorMessage: String?

    let store: RecipeStore
    let folder: Folder

    init(store: RecipeStore, folder: Folder) {
        self.store = store
        self.folder = folder
        _storedViewMode = AppStorage(
            wrappedValue: "list",
            "folderViewMode.\(folder.id.uuidString)"
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: UniSpace.s4) {
                    if members.isEmpty {
                        ContentUnavailableView {
                            Label("Empty folder", systemImage: "folder")
                        } description: {
                            Text(emptyMessage)
                        }
                        .padding(.top, UniSpace.s10)
                    } else if viewMode == .gallery {
                        RecipeGrid(
                            recipes: members,
                            store: store,
                            foldersForRecipe: { _ in [currentFolder] },
                            allowsDragging: false,
                            selection: isEditing ? $selectedIDs : nil
                        )
                    } else {
                        RecipeRows(
                            recipes: members,
                            store: store,
                            foldersForRecipe: { _ in [currentFolder] },
                            allowsDragging: false,
                            selection: isEditing ? $selectedIDs : nil
                        )
                    }
                }
            }
            .refreshable { await store.load() }
            .dockScrollTracking()
        }
        .toolbar(.hidden, for: .navigationBar)
        .uniCanvasBackground()
        .overlay {
            if isWorking {
                ProgressView()
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .sheet(item: $addSheet) { mode in
            FolderRecipeSelectionView(store: store, folder: currentFolder, mode: mode)
        }
        .sheet(item: $filing) { filing in
            FolderPickerSheet(
                filing: filing,
                destinations: destinations,
                recipes: store.recipes,
                recipeCount: selectedIDs.count,
                coverRefreshID: store.coverRefreshID(for:)
            ) { destination in
                Task { await file(into: destination, by: filing) }
            }
        }
        .confirmationDialog(
            trashTitle,
            isPresented: $showsTrashOptions,
            titleVisibility: .visible
        ) {
            Button("Remove from \(currentFolder.name)") { Task { await removeSelected() } }
            Button(deleteTitle, role: .destructive) { Task { await deleteSelected() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removing keeps the recipes in your kitchen. Deleting cannot be undone.")
        }
        .alert("Folder Error", isPresented: showsError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "The folder could not be changed.")
        }
        .onChange(of: members.map(\.id)) { _, memberIDs in
            selectedIDs.formIntersection(memberIDs)
        }
        .onChange(of: selectedIDs) { publishDockActions() }
        .onDisappear {
            isEditing = false
            selectedIDs.removeAll()
            dockOverride?.actions = nil
        }
    }

    /// Edit mode swaps the whole bar: the old one slides up and out while
    /// the new one slides down into its place.
    private var header: some View {
        ZStack {
            if isEditing {
                editBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                browseBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(height: UniTopBarMetrics.height)
        .clipped()
    }

    private var browseBar: some View {
        UniTopBar {
            HStack(spacing: UniSpace.s1) {
                UniBackButton()
                    .padding(.leading, -UniSpace.s2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentFolder.name)
                        .uniText(UniFont.title1)
                        .lineLimit(1)
                    Text(memberSummary)
                        .uniText(UniFont.meta)
                }
                .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            RecipeViewToggle(mode: viewModeBinding)
            UniIconButton("Edit", systemImage: "checkmark.circle", size: .navigation, isSelected: false) {
                toggleEditing()
            }
            UniIconButton("Add recipes", systemImage: "plus") { addSheet = .add }
        }
    }

    private var editBar: some View {
        UniTopBar {
            HStack(spacing: UniSpace.s1) {
                UniCloseButton("Done") { toggleEditing() }
                    .padding(.leading, -UniSpace.s2)
                VStack(alignment: .leading, spacing: 2) {
                    if currentFolder.isPermanent {
                        Text(currentFolder.name)
                            .uniText(UniFont.title1)
                            .lineLimit(1)
                    } else {
                        TextField("Folder name", text: $draftName)
                            .font(UniFont.title1.font)
                            .foregroundStyle(UniColor.ink1)
                            .submitLabel(.done)
                            .onSubmit { Task { await commitRename() } }
                    }
                    Text(selectionSummary)
                        .uniText(UniFont.meta)
                        .contentTransition(.numericText())
                }
                .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            UniTextButton(selectAllTitle, tint: UniColor.teal, style: .filled) { toggleAll() }
                .disabled(members.isEmpty)
        }
    }

    private var currentFolder: Folder {
        store.folders.first(where: { $0.id == folder.id }) ?? folder
    }

    private var members: [Recipe] {
        FolderPreview.members(of: currentFolder, in: store.recipes)
    }

    private var selectedRecipes: [Recipe] {
        members.filter { selectedIDs.contains($0.id) }
    }

    private var destinations: [Folder] {
        store.folders.filter { $0.id != currentFolder.id }
    }

    private var memberSummary: String {
        members.isEmpty ? "Empty" : members.count == 1 ? "1 recipe" : "\(members.count) recipes"
    }

    private var selectionSummary: String {
        selectedIDs.isEmpty ? "Select recipes" : "\(selectedIDs.count) selected"
    }

    private var selectAllTitle: String {
        !members.isEmpty && selectedIDs.count == members.count ? "Deselect All" : "Select All"
    }

    private var trashTitle: String {
        selectedIDs.count == 1 ? "1 recipe selected" : "\(selectedIDs.count) recipes selected"
    }

    private var deleteTitle: String {
        selectedIDs.count == 1 ? "Delete Recipe" : "Delete \(selectedIDs.count) Recipes"
    }

    private var emptyMessage: String {
        "Add recipes to start filling this folder."
    }

    private var viewMode: RecipeViewMode {
        storedViewMode == "gallery" ? .gallery : .list
    }

    private var viewModeBinding: Binding<RecipeViewMode> {
        Binding(
            get: { viewMode },
            set: { storedViewMode = $0 == .gallery ? "gallery" : "list" }
        )
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func toggleEditing() {
        if isEditing {
            Task { await commitRename() }
        } else {
            draftName = currentFolder.name
        }
        withAnimation(UniMotion.liquid) {
            isEditing.toggle()
            selectedIDs.removeAll()
            publishDockActions()
        }
    }

    private func publishDockActions() {
        guard isEditing else {
            dockOverride?.actions = nil
            return
        }
        dockOverride?.actions = [
            UniDockAction(
                title: "Remove",
                systemImage: "trash",
                isEnabled: !selectedIDs.isEmpty
            ) { showsTrashOptions = true },
            UniDockAction(
                title: "Add to",
                systemImage: "folder.badge.plus",
                isEnabled: !selectedIDs.isEmpty && !destinations.isEmpty
            ) { filing = .add },
            UniDockAction(
                title: "Relocate",
                systemImage: "arrow.forward.folder",
                isEnabled: !selectedIDs.isEmpty && !destinations.isEmpty
            ) { filing = .move },
        ]
    }

    private func toggleAll() {
        if selectedIDs.count == members.count {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(members.map(\.id))
        }
    }

    private func commitRename() async {
        let name = draftName.trimmed
        guard !currentFolder.isPermanent, !name.isEmpty, name != currentFolder.name else { return }
        await perform { try await store.renameFolder(currentFolder, to: name) }
    }

    private func removeSelected() async {
        let folderID = currentFolder.id
        await perform {
            for recipe in selectedRecipes {
                try await store.setFolder(folderID, for: recipe.id, assigned: false)
            }
        }
    }

    private func deleteSelected() async {
        await perform {
            for recipe in selectedRecipes {
                try await store.delete(recipe)
            }
        }
    }

    private func file(into destination: Folder, by filing: FolderFiling) async {
        await perform {
            switch filing {
            case .move:
                try await store.move(selectedRecipes, from: currentFolder, to: destination)
            case .add:
                try await store.add(selectedRecipes, to: destination)
            }
        }
    }

    private func perform(_ operation: () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await operation()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Whether picked recipes leave this folder or also stay in it.
private enum FolderFiling: Identifiable {
    case move
    case add

    var id: Self { self }

    func title(count: Int) -> String {
        let recipes = count == 1 ? "1 Recipe" : "\(count) Recipes"
        return switch self {
        case .move: "Move \(recipes)"
        case .add: "Add \(recipes) To"
        }
    }
}

/// Picks the folder that selected recipes are filed into.
private struct FolderPickerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let filing: FolderFiling
    let destinations: [Folder]
    let recipes: [Recipe]
    let recipeCount: Int
    let coverRefreshID: (UUID) -> UUID
    let onPick: (Folder) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                MasonryLayout(horizontalSpacing: UniSpace.s6, verticalSpacing: UniSpace.s5) {
                    ForEach(destinations) { destination in
                        Button {
                            onPick(destination)
                            dismiss()
                        } label: {
                            FolderTile(
                                folder: destination,
                                recipes: recipes,
                                shape: .landscape,
                                coverRefreshID: coverRefreshID
                            ) { _ in }
                        }
                        .buttonStyle(.uniPressable)
                    }
                }
                .padding(.horizontal, UniSpace.s8)
                .padding(.vertical, UniSpace.s4)
            }
            .navigationTitle(filing.title(count: recipeCount))
            .navigationBarTitleDisplayMode(.inline)
            .uniCanvasBackground()
            .toolbar {
                UniToolbarItem(placement: .cancellationAction) {
                    UniCloseButton("Cancel") { dismiss() }
                }
            }
        }
    }
}

extension FolderRecipeSelectionMode: Identifiable {
    var id: Self { self }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
