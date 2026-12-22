import SwiftUI

/// Picks the folders a recipe is in, as a gallery of folder covers. Each tap
/// files or unfiles the recipe at once; there's nothing to confirm.
struct FolderMembershipPanel: View {
    @State private var pending: Set<UUID> = []
    @State private var showsCreate = false
    @State private var draftName = ""
    @State private var createErrorMessage: String?
    @State private var creationAttempt = FolderCreationAttempt()
    @State private var errorMessage: String?

    let store: RecipeStore
    let recipeID: UUID
    @Binding var folderIDs: [UUID]

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            if let errorMessage {
                Text(errorMessage)
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.destructive)
                    .padding(.horizontal, UniSpace.s8)
            }
            MasonryLayout(horizontalSpacing: UniSpace.s6, verticalSpacing: UniSpace.s5) {
                NewFolderTile(shape: .landscape) {
                    draftName = ""
                    createErrorMessage = nil
                    showsCreate = true
                }
                .disabled(creationAttempt.isWorking)
                .accessibilityIdentifier("folder-membership-new-folder")

                ForEach(FolderOrdering.visible(store.folders)) { folder in
                    UniTileButton {
                        Task { await toggle(folder) }
                    } label: {
                        FolderTile(
                            folder: folder,
                            recipes: store.recipes,
                            shape: .landscape,
                            isSelected: folderIDs.contains(folder.id),
                            coverRefreshID: store.coverRefreshID(for:)
                        ) { _ in }
                    }
                    .disabled(pending.contains(folder.id))
                    .accessibilityIdentifier("folder-membership-\(folder.name)")
                }
            }
            .padding(.horizontal, UniSpace.s8)
        }
        .padding(.top, UniSpace.s2)
        .padding(.bottom, UniSpace.s6)
        .uniPanel(isPresented: $showsCreate, title: "New folder") { dismiss in
            FolderCreationPanel(
                name: $draftName,
                errorMessage: createErrorMessage,
                isCreating: creationAttempt.isWorking,
                create: { Task { await createAndSelectFolder(named: draftName, dismiss: dismiss) } },
                cancel: dismiss
            )
        }
    }

    /// Shows the change at once and undoes it if the save fails.
    private func toggle(_ folder: Folder) async {
        guard pending.insert(folder.id).inserted else { return }
        defer { pending.remove(folder.id) }
        let assigned = !folderIDs.contains(folder.id)
        folderIDs = FolderMembership.setting(folder.id, assigned: assigned, in: folderIDs)
        do {
            try await store.setFolder(folder.id, for: recipeID, assigned: assigned)
            errorMessage = nil
        } catch {
            // Other folder writes can finish while this one is in flight.
            folderIDs = FolderMembership.setting(folder.id, assigned: !assigned, in: folderIDs)
            errorMessage = "Couldn’t update \(folder.name). Try again."
        }
    }

    /// Closes the panel once the folder exists. A failed assignment then
    /// surfaces like any failed tile tap, and tapping the tile retries.
    private func createAndSelectFolder(named name: String, dismiss: @escaping () -> Void) async {
        let folder: Folder
        do {
            guard let created = try await creationAttempt.submit(
                named: name,
                create: { try await store.createFolder(named: $0) }
            ) else { return }
            folder = created
        } catch {
            createErrorMessage = error.localizedDescription
            return
        }
        createErrorMessage = nil
        dismiss()
        await toggle(folder)
    }
}

nonisolated enum FolderMembership {
    /// Bookmarking a recipe that's in no folder files it in Saved right away,
    /// so the bookmark means saved even if the cook picks nothing else.
    static func folderToSaveOnOpen(folderIDs: [UUID], folders: [Folder]) -> UUID? {
        guard folderIDs.isEmpty else { return nil }
        return folders.first { $0.permanentKind == .saved }?.id
    }

    static func setting(_ folderID: UUID, assigned: Bool, in folderIDs: [UUID]) -> [UUID] {
        if assigned {
            return folderIDs.contains(folderID) ? folderIDs : folderIDs + [folderID]
        }
        return folderIDs.filter { $0 != folderID }
    }
}
