import SwiftUI

struct FolderListView: View {
    @State private var showsCreate = false
    @State private var folderToRename: Folder?
    @State private var folderToDelete: Folder?
    @State private var draftName = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    let store: RecipeStore

    var body: some View {
        NavigationStack {
            Group {
                if store.folders.isEmpty {
                    ContentUnavailableView {
                        Label("No Folders", systemImage: "folder")
                    } description: {
                        Text("Create a folder to organize your recipes.")
                    } actions: {
                        Button("New Folder") { beginCreating() }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List(store.folders) { folder in
                        Label(folder.name, systemImage: "folder")
                            .swipeActions {
                                Button("Delete", role: .destructive) {
                                    folderToDelete = folder
                                }
                                Button("Rename") { beginRenaming(folder) }
                                    .tint(.blue)
                            }
                    }
                    .refreshable { await load() }
                }
            }
            .navigationTitle("Folders")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Folder", systemImage: "plus") { beginCreating() }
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
            .alert("New Folder", isPresented: $showsCreate) {
                TextField("Folder name", text: $draftName)
                Button("Cancel", role: .cancel) {}
                Button("Create") {
                    let name = draftName
                    Task { await create(name) }
                }
                    .disabled(draftName.trimmed.isEmpty)
            }
            .alert("Rename Folder", isPresented: showsRename) {
                TextField("Folder name", text: $draftName)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    if let folderToRename {
                        let name = draftName
                        Task { await rename(folderToRename, to: name) }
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
                    if let folderToDelete {
                        Task { await delete(folderToDelete) }
                    }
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

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
