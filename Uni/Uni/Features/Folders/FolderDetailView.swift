import SwiftUI

/// The recipes inside one folder, opened from Kitchen's strip or the folder
/// screen.
struct FolderDetailView: View {
    let store: RecipeStore
    let folder: Folder

    var body: some View {
        List {
            if members.isEmpty {
                ContentUnavailableView {
                    Label("Nothing filed here yet", systemImage: "folder")
                } description: {
                    Text("Drag a recipe onto this folder in Kitchen to file it.")
                }
                .listRowSeparator(.hidden)
            } else {
                ForEach(members) { recipe in
                    NavigationLink {
                        RecipeDetailView(store: store, recipe: recipe)
                    } label: {
                        RecipeRow(
                            recipe: recipe,
                            folders: [],
                            coverRefreshID: store.coverRefreshID(for: recipe.id)
                        )
                    }
                }
            }
        }
        .listStyle(.plain)
        .refreshable { await store.load() }
        .dockScrollTracking()
        .navigationTitle(folder.name)
    }

    private var members: [Recipe] {
        store.recipes.filter { $0.folderIDs.contains(folder.id) }
    }
}
