import SwiftUI

struct FolderDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage private var storedViewMode: String
    @State private var selectionMode: FolderRecipeSelectionMode?
    @State private var showsRename = false
    @State private var showsDelete = false
    @State private var draftName = ""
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
                            allowsDragging: false
                        )
                    } else {
                        RecipeRows(
                            recipes: members,
                            store: store,
                            foldersForRecipe: { _ in [currentFolder] },
                            allowsDragging: false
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
        .sheet(item: $selectionMode) { mode in
            FolderRecipeSelectionView(store: store, folder: currentFolder, mode: mode)
        }
        .alert("Rename Folder", isPresented: $showsRename) {
            TextField("Folder name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { Task { await rename() } }
                .disabled(draftName.trimmed.isEmpty)
        }
        .confirmationDialog(
            "Delete \(currentFolder.name)?",
            isPresented: $showsDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Folder", role: .destructive) { Task { await deleteFolder() } }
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

    private var header: some View {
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
                .contentShape(Rectangle())
                .onLongPressGesture { beginRenaming() }
                .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            RecipeViewToggle(mode: viewModeBinding)

            UniIconMenu("Folder actions", systemImage: "ellipsis") {
                Button { selectionMode = .edit } label: {
                    Label("Edit", systemImage: "checkmark.circle")
                }
                Button { selectionMode = .add } label: {
                    Label("Add to folder", systemImage: "plus")
                }
                if !currentFolder.isPermanent {
                    Button { beginRenaming() } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Divider()
                    Button(role: .destructive) { showsDelete = true } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var currentFolder: Folder {
        store.folders.first(where: { $0.id == folder.id }) ?? folder
    }

    private var members: [Recipe] {
        FolderPreview.members(of: currentFolder, in: store.recipes)
    }

    private var memberSummary: String {
        members.isEmpty ? "Empty" : members.count == 1 ? "1 recipe" : "\(members.count) recipes"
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

    private func beginRenaming() {
        guard !currentFolder.isPermanent else { return }
        draftName = currentFolder.name
        showsRename = true
    }

    private func rename() async {
        await perform { try await store.renameFolder(currentFolder, to: draftName) }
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

extension FolderRecipeSelectionMode: Identifiable {
    var id: Self { self }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
