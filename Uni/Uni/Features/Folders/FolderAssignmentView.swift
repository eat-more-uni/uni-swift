import SwiftUI

struct FolderAssignmentView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedFolderIDs: Set<UUID>
    @State private var updatingFolderID: UUID?
    @State private var errorMessage: String?

    let store: RecipeStore
    let recipeID: UUID
    let onChanged: (Set<UUID>) -> Void

    init(
        store: RecipeStore,
        recipeID: UUID,
        selectedFolderIDs: [UUID],
        onChanged: @escaping (Set<UUID>) -> Void
    ) {
        self.store = store
        self.recipeID = recipeID
        self.onChanged = onChanged
        _selectedFolderIDs = State(initialValue: Set(selectedFolderIDs))
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.folders.isEmpty {
                    ContentUnavailableView {
                        Label("No Folders", systemImage: "folder")
                    } description: {
                        Text("Create a folder from the Folders tab first.")
                    } actions: {
                        Button("Go to Folders") { dismiss() }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List(store.folders) { folder in
                        Button {
                            Task { await toggle(folder) }
                        } label: {
                            HStack {
                                Text(folder.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if updatingFolderID == folder.id {
                                    ProgressView()
                                } else if selectedFolderIDs.contains(folder.id) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                        .disabled(updatingFolderID != nil)
                    }
                }
            }
            .navigationTitle("Folders")
            .navigationBarTitleDisplayMode(.inline)
            .uniCanvasBackground()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                do {
                    try await store.loadFolders()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .alert("Couldn’t Update Folders", isPresented: showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "The folder assignment could not be updated.")
            }
        }
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func toggle(_ folder: Folder) async {
        let assigned = !selectedFolderIDs.contains(folder.id)
        updatingFolderID = folder.id
        defer { updatingFolderID = nil }

        do {
            try await store.setFolder(folder.id, for: recipeID, assigned: assigned)
            if assigned {
                selectedFolderIDs.insert(folder.id)
            } else {
                selectedFolderIDs.remove(folder.id)
            }
            onChanged(selectedFolderIDs)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
