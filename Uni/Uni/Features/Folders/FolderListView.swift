import SwiftUI

struct FolderListView: View {
    @State private var showsCreate = false
    @State private var folderToRename: Folder?
    @State private var folderToDelete: Folder?
    @State private var selectionSheet: FolderSelectionSheet?
    @State private var draftName = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    let store: RecipeStore
    /// Where each folder's cover zooms from when it opens.
    var zoomNamespace: Namespace.ID? = nil
    let open: (FolderZoomRoute) -> Void

    var body: some View {
        VStack(spacing: 0) {
            topBar

            Group {
                if store.folders.isEmpty {
                    ProgressView("Loading folders")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    gallery
                }
            }
        }
        .uniCanvasBackground()
        .toolbar(.hidden, for: .navigationBar)
        .overlay {
            if isWorking {
                ProgressView()
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .task { await load() }
        .sheet(item: $selectionSheet) { sheet in
            FolderRecipeSelectionView(store: store, folder: sheet.folder, mode: sheet.mode)
        }
        .alert("New Folder", isPresented: $showsCreate) {
            TextField("Folder name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { Task { await create(draftName) } }
                .disabled(draftName.trimmed.isEmpty)
        }
        .alert("Rename Folder", isPresented: showsRename) {
            TextField("Folder name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let folderToRename {
                    Task { await rename(folderToRename, to: draftName) }
                }
            }
            .disabled(draftName.trimmed.isEmpty)
        }
        .confirmationDialog(
            "Delete \(folderToDelete?.name ?? "folder")?",
            isPresented: showsDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Folder", role: .destructive) {
                if let folderToDelete { Task { await delete(folderToDelete) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Recipes in this folder will be kept.")
        }
        .alert("Folder Error", isPresented: showsError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "The folder could not be changed.")
        }
    }

    private var topBar: some View {
        UniTopBar {
            HStack(spacing: UniSpace.s1) {
                UniBackButton()
                    .padding(.leading, -UniSpace.s2)
                Text("Folders")
                    .uniText(UniFont.section)
                    .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            UniIconButton("New Folder", systemImage: "plus", tint: UniColor.ink1) { beginCreating() }
        }
    }

    private var gallery: some View {
        ScrollView {
            MasonryLayout(horizontalSpacing: UniSpace.s6, verticalSpacing: UniSpace.s5) {
                ForEach(store.folders) { folder in
                    FolderTile(
                        folder: folder,
                        recipes: store.recipes,
                        shape: .landscape,
                        zoomNamespace: zoomNamespace,
                        coverRefreshID: store.coverRefreshID(for:)
                    ) { recipes in
                        file(recipes, into: folder)
                    }
                    .contextMenu { actions(for: folder) }
                    .contractExpandTap {
                        open(FolderZoomRoute(folder: folder, coverShape: .landscape))
                    }
                }
            }
            .padding(.horizontal, UniSpace.s8)
            .padding(.vertical, UniSpace.s4)
        }
        .refreshable { await load() }
    }

    @ViewBuilder
    private func actions(for folder: Folder) -> some View {
        Button { selectionSheet = .init(folder: folder, mode: .edit) } label: {
            Label("Edit", systemImage: "checkmark.circle")
        }
        Button { selectionSheet = .init(folder: folder, mode: .add) } label: {
            Label("Add to folder", systemImage: "plus")
        }
        if !folder.isPermanent {
            Button { beginRenaming(folder) } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive) { folderToDelete = folder } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private var showsRename: Binding<Bool> {
        Binding(
            get: { folderToRename != nil },
            set: { if !$0 { folderToRename = nil } }
        )
    }

    private var showsDelete: Binding<Bool> {
        Binding(
            get: { folderToDelete != nil },
            set: { if !$0 { folderToDelete = nil } }
        )
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func beginCreating() {
        draftName = ""
        showsCreate = true
    }

    private func beginRenaming(_ folder: Folder) {
        guard !folder.isPermanent else { return }
        draftName = folder.name
        folderToRename = folder
    }

    private func load() async {
        do {
            try await store.loadFolders()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func create(_ name: String) async {
        await perform { try await store.createFolder(named: name) }
    }

    private func rename(_ folder: Folder, to name: String) async {
        await perform { try await store.renameFolder(folder, to: name) }
    }

    private func delete(_ folder: Folder) async {
        await perform { try await store.deleteFolder(folder) }
    }

    private func file(_ recipes: [Recipe], into folder: Folder) {
        Task {
            await perform {
                for recipe in recipes {
                    try await store.setFolder(folder.id, for: recipe.id, assigned: true)
                }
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

private struct FolderSelectionSheet: Identifiable {
    let folder: Folder
    let mode: FolderRecipeSelectionMode

    var id: String { "\(folder.id)-\(mode.id)" }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
