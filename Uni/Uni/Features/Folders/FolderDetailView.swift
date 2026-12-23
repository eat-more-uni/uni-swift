import SwiftUI

struct FolderDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(RecipeViewMode.storageKey) private var viewMode: RecipeViewMode = .gallery
    @State private var addSheet: FolderRecipeSelectionMode?
    @State private var selection = SelectionState<Recipe.ID>()
    @State private var draftName = ""
    @State private var filing: FolderFiling?
    @State private var showsFolderOptions = false
    @State private var showsTrashOptions = false
    @State private var showsDeleteFolder = false
    @FocusState private var isNameFocused: Bool
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var slot = UUID()
    let store: RecipeStore
    let folder: Folder

    var body: some View {
        UniScreen(empty: store.kitchenState(in: slot)?.isSettledEmpty == true ? emptyState : nil) {
            header
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: UniSpace.s4) {
                    if viewMode == .gallery {
                        RecipeMasonry(
                            recipes: members,
                            store: store,
                            allowsDragging: false,
                            selection: selection.isActive ? $selection.selected : nil
                        )
                    } else {
                        RecipeRowList(
                            recipes: members,
                            store: store,
                            allowsDragging: false,
                            selection: selection.isActive ? $selection.selected : nil
                        )
                    }
                }
                .padding(.top, UniSpace.s4)
                KitchenPageFooter(
                    state: store.kitchenState(in: slot),
                    loadMore: { store.loadMoreKitchenRecipes(in: slot) },
                    retry: { store.retryKitchenQuery(in: slot) }
                )
            }
            .refreshable {
                await store.load()
                await store.refreshKitchenQuery(in: slot)?.value
            }
            .dockScrollTracking()
        }
        .task { store.startKitchenQuery(KitchenQuery(folderID: folder.id), in: slot) }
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
        .uniPanel(isPresented: $showsFolderOptions) { dismiss in
            UniPanelActionList(actions: folderOptions(dismiss: dismiss))
        }
        .uniPanel(item: $filing, title: { $0.title(count: selection.selected.count) }) { filing, dismiss in
            FolderPicker(
                destinations: destinations,
                recipes: store.recipes,
                coverRefreshID: store.coverRefreshID(for:)
            ) { destination in
                dismiss()
                Task { await file(into: destination, by: filing) }
            }
        }
        .uniConfirm(
            isPresented: $showsTrashOptions,
            title: "Remove from this folder?",
            message: selection.selected.count == 1
                ? "The recipe will stay in your collection."
                : "The recipes will stay in your collection.",
            choice: .confirm("Remove") { Task { await removeSelected() } }
        )
        .uniConfirm(
            isPresented: $showsDeleteFolder,
            edge: .top,
            title: "Delete this folder?",
            message: "Recipes will not be deleted.",
            choice: .destructive("Delete") { Task { await deleteFolder() } }
        )
        .alert("Folder Error", isPresented: showsError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "The folder could not be changed.")
        }
        .onChange(of: members.map(\.id)) { _, memberIDs in
            selection.keepOnly(memberIDs)
        }
        .selectionDock(isActive: selection.isActive, actions: dockActions)
        .onDisappear {
            store.endKitchenQuery(in: slot)
            selection.exit()
        }
    }

    private var header: some View {
        SelectionHeader(isActive: selection.isActive) {
            browseBar
        } selecting: {
            editBar
        }
    }

    private var browseBar: some View {
        UniTopBar {
            HStack(spacing: UniSpace.s3) {
                UniFloatingButton("Back", systemImage: "chevron.left") { dismiss() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentFolder.name)
                        .uniText(UniFont.section)
                        .lineLimit(1)
                    Text(memberSummary)
                        .uniText(UniFont.meta)
                }
                .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            Button { showsFolderOptions = true } label: {
                FolderFloatingOptionsLabel()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Folder options")
        }
    }

    private var editBar: some View {
        UniTopBar {
            HStack(spacing: UniSpace.s3) {
                UniFloatingButton("Done editing", systemImage: "xmark") { toggleEditing() }
                VStack(alignment: .leading, spacing: 2) {
                    if currentFolder.isPermanent {
                        Text(currentFolder.name)
                            .uniText(UniFont.section)
                            .lineLimit(1)
                    } else {
                        TextField("Folder name", text: $draftName)
                            .font(UniFont.section.font)
                            .foregroundStyle(UniColor.ink1)
                            .submitLabel(.done)
                            .focused($isNameFocused)
                            .onSubmit { Task { await commitRename() } }
                    }
                    Text(selection.summary(noun: "recipes"))
                        .uniText(UniFont.meta)
                        .contentTransition(.numericText())
                }
                .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            UniFloatingTextButton(
                selection.selectAllTitle(for: members.map(\.id)),
                widestTitle: "Deselect All"
            ) {
                selection.toggleAll(of: members.map(\.id))
            }
            .disabled(members.isEmpty)
        }
    }

    private var currentFolder: Folder {
        store.folders.first(where: { $0.id == folder.id }) ?? folder
    }

    private var members: [Recipe] {
        store.kitchenRecipes(in: slot)
    }

    private var selectedRecipes: [Recipe] {
        selection.selected.compactMap { store.loadedRecipe(id: $0) }
    }

    private var destinations: [Folder] {
        store.folders.filter { $0.id != currentFolder.id }
    }

    private var memberSummary: String {
        let count = store.kitchenState(in: slot)?.summary?.folders.first { $0.id == folder.id }?.recipeCount
            ?? members.count
        return count == 0 ? "Empty" : count == 1 ? "1 recipe" : "\(count) recipes"
    }

    private var emptyState: UniEmptyState {
        UniEmptyState(
            title: "Empty folder",
            message: "Add recipes to start filling this folder.",
            systemImage: "folder",
            action: .init(title: "Add recipes") { addSheet = .add }
        )
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func toggleEditing() {
        if selection.isActive {
            Task { await commitRename() }
        } else {
            draftName = currentFolder.name
        }
        withAnimation(UniMotion.liquid) {
            if selection.isActive { selection.exit() } else { selection.enter() }
        }
    }

    private var dockActions: [UniDockAction] {
        let hasSelection = !selection.selected.isEmpty
        return [
            UniDockAction(title: "Remove", systemImage: "trash", isEnabled: hasSelection) {
                showsTrashOptions = true
            },
            UniDockAction(
                title: "Add to",
                systemImage: "folder.badge.plus",
                isEnabled: hasSelection && !destinations.isEmpty
            ) { filing = .add },
            UniDockAction(
                title: "Move to",
                systemImage: "arrow.forward.folder",
                isEnabled: hasSelection && !destinations.isEmpty
            ) { filing = .move },
        ]
    }

    private func folderOptions(dismiss: @escaping () -> Void) -> [UniPanelAction] {
        var actions = [
            UniPanelAction("Add recipes") { after(dismiss) { addSheet = .add } },
            UniPanelAction("Edit") { after(dismiss) { toggleEditing() } },
        ]
        if !currentFolder.isPermanent {
            actions.append(
                UniPanelAction("Delete", role: .destructive) {
                    after(dismiss) { showsDeleteFolder = true }
                }
            )
        }
        return actions
    }

    private func after(_ dismissPanel: @escaping () -> Void, _ action: @escaping () -> Void) {
        dismissPanel()
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            action()
        }
    }

    private func commitRename() async {
        let name = draftName.trimmed
        guard !currentFolder.isPermanent, !name.isEmpty, name != currentFolder.name else { return }
        await perform { try await store.renameFolder(currentFolder, to: name) }
    }

    private func deleteFolder() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await store.deleteFolder(currentFolder)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeSelected() async {
        let folderID = currentFolder.id
        await perform {
            for recipe in selectedRecipes {
                try await store.setFolder(folderID, for: recipe.id, assigned: false)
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

private struct FolderFloatingOptionsLabel: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UniFloatingButtonMetrics.cornerRadius)
        UniOptionsGlyph()
            .foregroundStyle(UniColor.action)
            .frame(width: UniFloatingButtonMetrics.size, height: UniFloatingButtonMetrics.size)
            .contentShape(shape)
            .uniGlass(in: shape)
            .uniShadow(.floatSmall)
    }
}

/// The folders that selected recipes can be filed into.
private struct FolderPicker: View {
    let destinations: [Folder]
    let recipes: [Recipe]
    let coverRefreshID: (UUID) -> UUID
    let onPick: (Folder) -> Void

    var body: some View {
        MasonryLayout(horizontalSpacing: UniSpace.s6, verticalSpacing: UniSpace.s5) {
            ForEach(destinations) { destination in
                UniTileButton {
                    onPick(destination)
                } label: {
                    FolderTile(
                        folder: destination,
                        recipes: recipes,
                        shape: .landscape,
                        coverRefreshID: coverRefreshID
                    ) { _ in }
                }
            }
        }
        .padding(.horizontal, UniSpace.s8)
        .padding(.top, UniSpace.s2)
        .padding(.bottom, UniSpace.s6)
    }
}

extension FolderRecipeSelectionMode: Identifiable {
    var id: Self { self }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
