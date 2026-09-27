import SwiftUI

struct FolderDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(UniDockOverride.self) private var dockOverride: UniDockOverride?
    @AppStorage private var storedViewMode: String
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
        _storedViewMode = AppStorage(
            wrappedValue: "gallery",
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
        .sheet(isPresented: $showsTrashOptions) {
            RemoveRecipesSheet(
                recipeCount: selectedIDs.count,
                onRemove: { Task { await removeSelected() } }
            )
        }
        .topSheet(isPresented: $showsDeleteFolder) { dismiss in
            DeleteFolderPanel {
                dismiss()
            } onDelete: {
                dismiss()
                Task { await deleteFolder() }
            }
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
                                    .fill(isNameFocused ? UniColor.teal : UniColor.hairlineStrong)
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
                UniTextButton("Delete", tint: .red) { showsDeleteFolder = true }
            }
            UniTextButton(
                selectAllTitle,
                tint: UniColor.teal,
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

    private var emptyMessage: String {
        "Add recipes to start filling this folder."
    }

    private var viewMode: RecipeViewMode {
        storedViewMode == "list" ? .list : .gallery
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

/// Confirms taking selected recipes out of this folder. Comes up from the
/// bottom like the other recipe actions.
private struct RemoveRecipesSheet: View {
    @Environment(\.dismiss) private var dismiss

    let recipeCount: Int
    let onRemove: () -> Void

    var body: some View {
        FittedSheet("Remove from this folder?") {
            VStack(alignment: .leading, spacing: UniSpace.s4) {
                Text(recipeCount == 1
                    ? "The recipe will stay in your collection."
                    : "The recipes will stay in your collection.")
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.ink3)

                HStack(spacing: UniSpace.s3) {
                    UniWideButton("Remove", tint: UniColor.teal) {
                        dismiss()
                        onRemove()
                    }
                    UniWideButton("Cancel", tint: UniColor.gray, style: .plain) {
                        dismiss()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, UniSpace.s5)
            .padding(.bottom, UniSpace.s4)
        }
    }
}

/// Confirms deleting the folder itself. Drops from the top, so it reads as
/// weightier than the recipe actions that rise from the bottom.
private struct DeleteFolderPanel: View {
    let onCancel: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("Delete this folder?")
                .uniText(UniFont.section)
                .padding(.top, UniSpace.s2)

            Text("Recipes will not be deleted.")
                .uniText(UniFont.bodySmall)
                .foregroundStyle(UniColor.ink3)

            HStack(spacing: UniSpace.s3) {
                UniWideButton("Cancel", tint: UniColor.ink1, style: .plain, action: onCancel)
                UniWideButton("Delete", tint: .red, style: .plain, action: onDelete)
            }
            .padding(.top, UniSpace.s2)
        }
        .padding(.horizontal, UniSpace.s5)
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
        FittedSheet(filing.title(count: recipeCount)) {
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
            .padding(.top, UniSpace.s2)
            .padding(.bottom, UniSpace.s6)
        }
    }
}

extension FolderRecipeSelectionMode: Identifiable {
    var id: Self { self }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
