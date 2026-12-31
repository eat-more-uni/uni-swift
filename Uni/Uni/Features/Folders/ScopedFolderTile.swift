import SwiftUI

struct ScopedFolderTile: View {
    let store: RecipeStore
    let folder: Folder
    var shape: FolderTileShape = .landscape
    var isSelected: Bool? = nil

    @State private var slot = UUID()

    private var recipes: [Recipe] { store.kitchenRecipes(in: slot) }

    var body: some View {
        FolderTile(
            folder: folder,
            recipes: recipes,
            count: store.kitchenState(in: slot)?.folderCount(folder.id, loaded: recipes.count),
            showsUnknownCount: false,
            shape: shape,
            isSelected: isSelected,
            coverRefreshID: store.coverRefreshID(for:)
        ) { _ in }
        .task { store.startKitchenQuery(KitchenQuery(folderID: folder.id), in: slot) }
        .onDisappear { store.endKitchenQuery(in: slot) }
    }
}
