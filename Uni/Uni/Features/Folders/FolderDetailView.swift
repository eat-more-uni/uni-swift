import SwiftUI

/// The recipes inside one folder, opened from Kitchen's strip or the folder
/// screen.
struct FolderDetailView: View {
    let store: RecipeStore
    let folder: Folder

    var body: some View {
        ScrollView {
            if members.isEmpty {
                ContentUnavailableView {
                    Label("Nothing filed here yet", systemImage: "folder")
                } description: {
                    Text("Drag a recipe onto this folder in Kitchen to file it.")
                }
                .padding(.top, UniSpace.s10)
            } else {
                RecipeRows(
                    recipes: members,
                    store: store,
                    foldersForRecipe: { _ in [folder] },
                    allowsDragging: false
                )
            }
        }
        .refreshable { await store.load() }
        .dockScrollTracking()
        .navigationTitle(folder.name)
        .uniCanvasBackground()
    }

    private var members: [Recipe] {
        store.recipes.filter { $0.folderIDs.contains(folder.id) }
    }
}
