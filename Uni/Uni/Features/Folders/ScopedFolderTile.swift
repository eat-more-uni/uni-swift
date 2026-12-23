import SwiftUI

struct ScopedFolderTile: View {
    let store: RecipeStore
    let folder: Folder
    var shape: FolderTileShape = .landscape
    var isSelected: Bool? = nil

    @State private var slot = UUID()

    var body: some View {
        FolderTile(
            folder: folder,
            recipes: store.kitchenRecipes(in: slot),
            count: store.kitchenState(in: slot)?.summary?.folders.first { $0.id == folder.id }?.recipeCount,
            shape: shape,
            isSelected: isSelected,
            coverRefreshID: store.coverRefreshID(for:)
        ) { _ in }
        .task { store.startKitchenQuery(KitchenQuery(folderID: folder.id), in: slot) }
        .onDisappear { store.endKitchenQuery(in: slot) }
    }
}
