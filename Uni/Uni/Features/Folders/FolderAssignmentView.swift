import SwiftUI

struct FolderAssignmentView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedFolderIDs: Set<UUID>
    @State private var originalFolderIDs: Set<UUID>
    @State private var isLoading = true
    @State private var isSaving = false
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
        let selected = Set(selectedFolderIDs)
        self.store = store
        self.recipeID = recipeID
        self.onChanged = onChanged
        _selectedFolderIDs = State(initialValue: selected)
        _originalFolderIDs = State(initialValue: selected)
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading folders")
                } else {
                    List(assignableFolders) { folder in
                        Button { toggle(folder) } label: {
                            HStack {
                                Label(folder.name, systemImage: folderIcon(folder))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(
                                    systemName: selectedFolderIDs.contains(folder.id)
                                        ? "checkmark.circle.fill"
                                        : "circle"
                                )
                                .foregroundStyle(
                                    selectedFolderIDs.contains(folder.id) ? UniColor.selected : UniColor.gray
                                )
                            }
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .navigationTitle("Add to folder")
            .navigationBarTitleDisplayMode(.inline)
            .uniCanvasBackground()
            .toolbar {
                UniToolbarItem(placement: .cancellationAction) {
                    UniCloseButton("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                UniToolbarItem(placement: .confirmationAction) {
                    UniTextButton("Save") { Task { await save() } }
                        .disabled(isLoading || isSaving)
                }
            }
            .overlay {
                if isSaving {
                    ProgressView()
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .task { await load() }
            .alert("Couldn’t Update Folders", isPresented: showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "The folder assignment could not be updated.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var assignableFolders: [Folder] {
        store.folders
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func folderIcon(_ folder: Folder) -> String {
        folder.permanentKind == .saved ? "bookmark" : "folder"
    }

    private func toggle(_ folder: Folder) {
        if selectedFolderIDs.contains(folder.id) {
            selectedFolderIDs.remove(folder.id)
        } else {
            selectedFolderIDs.insert(folder.id)
        }
    }

    private func load() async {
        defer { isLoading = false }
        do {
            try await store.loadFolders()
            if let saved = store.folders.first(where: { $0.permanentKind == .saved }) {
                selectedFolderIDs.insert(saved.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        do {
            for folderID in selectedFolderIDs.subtracting(originalFolderIDs) {
                try await store.setFolder(folderID, for: recipeID, assigned: true)
            }
            for folderID in originalFolderIDs.subtracting(selectedFolderIDs) {
                try await store.setFolder(folderID, for: recipeID, assigned: false)
            }
            onChanged(selectedFolderIDs)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
