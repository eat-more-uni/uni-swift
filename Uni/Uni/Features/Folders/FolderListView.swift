import SwiftUI

struct FolderListView: View {
    @State private var showsCreate = false
    @State private var folderToRename: Folder?
    @State private var folderToDelete: Folder?
    @State private var selectionSheet: FolderSelectionSheet?
    @State private var draftName = ""
    @State private var createErrorMessage: String?
    @State private var renameErrorMessage: String?
    @State private var isWorking = false
    @State private var errorMessage: String?

    let store: RecipeStore
    /// Where each folder's cover zooms from when it opens.
    var zoomNamespace: Namespace.ID? = nil
    let open: (FolderZoomRoute) -> Void

    var body: some View {
        UniScreen("Folders", showsBack: true) {
            UniIconButton("New Folder", systemImage: "plus") { beginCreating() }
        } content: {
            if store.folders.isEmpty {
                ProgressView("Loading folders")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                gallery
            }
        }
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
        .uniPanel(isPresented: $showsCreate, title: "New folder") { dismiss in
            FolderCreationPanel(
                name: $draftName,
                errorMessage: createErrorMessage,
                isCreating: isWorking,
                create: { Task { await create(draftName, dismiss: dismiss) } },
                cancel: dismiss
            )
        }
        .uniPanel(isPresented: showsRename, title: "Rename folder") { dismiss in
            FolderCreationPanel(
                name: $draftName,
                errorMessage: renameErrorMessage,
                isCreating: isWorking,
                message: nil,
                actionTitle: "Save",
                creatingTitle: "Saving…",
                create: {
                    if let folderToRename {
                        Task { await rename(folderToRename, to: draftName, dismiss: dismiss) }
                    }
                },
                cancel: dismiss
            )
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
        createErrorMessage = nil
        showsCreate = true
    }

    private func beginRenaming(_ folder: Folder) {
        guard !folder.isPermanent else { return }
        draftName = folder.name
        renameErrorMessage = nil
        folderToRename = folder
    }

    private func load() async {
        do {
            try await store.loadFolders()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func create(_ name: String, dismiss: @escaping () -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await store.createFolder(named: name)
            dismiss()
        } catch {
            createErrorMessage = error.localizedDescription
        }
    }

    private func rename(_ folder: Folder, to name: String, dismiss: @escaping () -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await store.renameFolder(folder, to: name)
            dismiss()
        } catch {
            renameErrorMessage = error.localizedDescription
        }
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
