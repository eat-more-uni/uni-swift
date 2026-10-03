import SwiftUI

/// Picks the folders a recipe is in, as a gallery of folder covers. Each tap
/// files or unfiles the recipe at once; there's nothing to confirm.
struct FolderMembershipPanel: View {
    @State private var pending: Set<UUID> = []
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
        .sensoryFeedback(.selection, trigger: folderIDs)
    }

    /// Shows the change at once and undoes it if the save fails.
    private func toggle(_ folder: Folder) async {
        let before = folderIDs
        let assigned = !before.contains(folder.id)
        folderIDs = FolderMembership.toggling(folder.id, in: before)
        pending.insert(folder.id)
        defer { pending.remove(folder.id) }
        do {
            try await store.setFolder(folder.id, for: recipeID, assigned: assigned)
            errorMessage = nil
        } catch {
            folderIDs = before
            errorMessage = "Couldn’t update \(folder.name). Try again."
        }
    }
}

nonisolated enum FolderMembership {
    /// Bookmarking a recipe that's in no folder files it in Saved right away,
    /// so the bookmark means saved even if the cook picks nothing else.
    static func folderToSaveOnOpen(folderIDs: [UUID], folders: [Folder]) -> UUID? {
        guard folderIDs.isEmpty else { return nil }
        return folders.first { $0.permanentKind == .saved }?.id
    }

    static func toggling(_ folderID: UUID, in folderIDs: [UUID]) -> [UUID] {
        folderIDs.contains(folderID) ? folderIDs.filter { $0 != folderID } : folderIDs + [folderID]
    }
}
