import SwiftUI

struct FolderDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(UniDockOverride.self) private var dockOverride: UniDockOverride?
    @AppStorage(RecipeViewMode.storageKey) private var viewMode: RecipeViewMode = .gallery
    @State private var addSheet: FolderRecipeSelectionMode?
    @State private var isEditing = false
    @State private var selectedIDs: Set<Recipe.ID> = []
    @State private var draftName = ""
    @State private var filing: FolderFiling?
    @State private var showsTrashOptions = false
    @State private var showsDeleteFolder = false
    @FocusState private var isNameFocused: Bool
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var gatherPhase: RecipeGatherPhase
    private let coverShape: FolderTileShape

    let store: RecipeStore
    let folder: Folder

    /// - Parameter opensFrom: the shape of the cover a zoom opened this folder
    ///   from. The page starts with the cover recipes in that mosaic, then
    ///   scatters them to their places.
    init(store: RecipeStore, folder: Folder, opensFrom coverShape: FolderTileShape? = nil) {
        self.store = store
        self.folder = folder
        self.coverShape = coverShape ?? .landscape
        _gatherPhase = State(initialValue: coverShape == nil ? .settled : .gathered)
    }

    var body: some View {
        UniScreen(empty: members.isEmpty ? emptyState : nil) {
            header
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: UniSpace.s4) {
                    if viewMode == .gallery {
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
                .padding(.top, UniSpace.s4)
            }
            .refreshable { await store.load() }
            .dockScrollTracking()
            .overlayPreferenceValue(RecipeCoverAnchorsKey.self) { landings in
                if gatherPhase != .settled {
                    flyingCovers(to: landings)
                }
            }
            .environment(\.recipeGathering, gathering)
        }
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
        .uniPanel(item: $filing, title: { $0.title(count: selectedIDs.count) }) { filing, dismiss in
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
            message: selectedIDs.count == 1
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
            selectedIDs.formIntersection(memberIDs)
        }
        .onChange(of: selectedIDs) { publishDockActions() }
        .task {
            guard gatherPhase == .gathered else { return }
            try? await Task.sleep(for: UniMotion.scatterDelay)
            withAnimation(UniMotion.scatter) { gatherPhase = .scattering }
            try? await Task.sleep(for: UniMotion.scatterDuration)
            gatherPhase = .settled
        }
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
                        .uniText(UniFont.section)
                        .lineLimit(1)
                    Text(memberSummary)
                        .uniText(UniFont.meta)
                }
                .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            UniIconButton("Edit", systemImage: "checkmark.circle", size: .navigation) {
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
                            .uniText(UniFont.section)
                            .lineLimit(1)
                    } else {
                        TextField("Folder name", text: $draftName)
                            .font(UniFont.section.font)
                            .foregroundStyle(UniColor.ink1)
                            .submitLabel(.done)
                            .focused($isNameFocused)
                            .onSubmit { Task { await commitRename() } }
                            .padding(.bottom, 2)
                            .overlay(alignment: .bottom) {
                                Rectangle()
                                    .fill(isNameFocused ? UniColor.selected : UniColor.hairlineStrong)
                                    .frame(height: isNameFocused ? 2 : 1.5)
                                    .animation(UniMotion.standard, value: isNameFocused)
                            }
                    }
                    Text(selectionSummary)
                        .uniText(UniFont.meta)
                        .contentTransition(.numericText())
                }
                .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            if !currentFolder.isPermanent {
                UniTextButton("Delete", tint: UniColor.destructive) { showsDeleteFolder = true }
            }
            UniTextButton(
                selectAllTitle,
                tint: UniColor.selected,
                style: .filled,
                widestTitle: "Deselect All"
            ) { toggleAll() }
                .disabled(members.isEmpty)
        }
    }

    private var coverRecipes: [Recipe] {
        FolderPreview.coverRecipes(of: currentFolder, in: store.recipes)
    }

    private var gathering: RecipeGathering? {
        guard gatherPhase != .settled else { return nil }
        return RecipeGathering(flyingIDs: coverRecipes.map(\.id), phase: gatherPhase)
    }

    /// Copies of the cover recipes that start in the folder's mosaic at the
    /// top of the page, filled and clipped as they were on the cover, and fly
    /// to where each recipe sits in the page.
    private func flyingCovers(to landings: [Recipe.ID: Anchor<CGRect>]) -> some View {
        GeometryReader { proxy in
            let mosaic = mosaicFrame(in: proxy.size)
            ForEach(Array(coverRecipes.enumerated()), id: \.element.id) { index, recipe in
                let cell = FolderMosaicGeometry.cell(index, of: coverShape, in: mosaic.size)
                    .offsetBy(dx: mosaic.minX, dy: mosaic.minY)
                let landing = landings[recipe.id].map { proxy[$0] } ?? cell
                let frame = gatherPhase == .gathered ? cell : landing
                RecipeCoverImage(
                    path: recipe.coverPath,
                    refreshID: store.coverRefreshID(for: recipe.id)
                )
                .frame(width: frame.width, height: frame.height)
                .clipShape(RoundedRectangle(cornerRadius: gatherPhase == .gathered ? 0 : UniRadius.md))
                .position(x: frame.midX, y: frame.midY)
            }
        }
        .allowsHitTesting(false)
    }

    /// The mosaic at the top of the page, as wide as the page allows but no
    /// taller than it, so an upright cover still fits on screen.
    private func mosaicFrame(in size: CGSize) -> CGRect {
        let available = CGSize(width: size.width - UniSpace.s4 * 2, height: size.height - UniSpace.s4)
        let width = min(available.width, available.height * coverShape.aspectRatio)
        return CGRect(
            x: (size.width - width) / 2,
            y: UniSpace.s2 + UniSpace.s4,
            width: width,
            height: width / coverShape.aspectRatio
        )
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
                title: "Move to",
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
