import SwiftUI

struct LibraryView: View {
    @State private var store = RecipeStore()
    let onNewRecipe: () -> Void

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Library")
        }
        .task { await store.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch store.loadState {
        case .idle, .loading:
            ProgressView("Loading recipes")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded where store.recipes.isEmpty:
            ContentUnavailableView {
                Label("No recipes yet", systemImage: "book.closed")
            } description: {
                Text("Create a recipe to start your library.")
            } actions: {
                Button("New recipe", action: onNewRecipe)
                    .buttonStyle(.borderedProminent)
            }
        case .loaded:
            List(store.recipes) { recipe in
                RecipeRow(recipe: recipe)
            }
            .refreshable { await store.load() }
        case .offline:
            unavailable(
                title: "You're offline",
                systemImage: "wifi.slash",
                description: "Check your connection and try again."
            )
        case .failed(let error):
            unavailable(
                title: "Couldn't load recipes",
                systemImage: "exclamationmark.triangle",
                description: error.localizedDescription
            )
        }
    }

    private func unavailable(
        title: String,
        systemImage: String,
        description: String
    ) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(description)
        } actions: {
            Button("Try again") {
                Task { await store.load() }
            }
            .buttonStyle(.borderedProminent)
        }
    }

}

private struct RecipeRow: View {
    let recipe: Recipe

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10)
                .fill(.quaternary)
                .frame(width: 64, height: 64)
                .overlay {
                    Image(systemName: "fork.knife")
                        .foregroundStyle(.secondary)
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(recipe.displayTitle)
                    .font(.headline)

                HStack(spacing: 8) {
                    if recipe.status == .draft {
                        Text("Draft")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.orange.opacity(0.15), in: Capsule())
                            .foregroundStyle(.orange)
                    }

                    Label(folderText, systemImage: "folder")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var folderText: String {
        switch recipe.folderCount {
        case 0: "No folders"
        case 1: "1 folder"
        default: "\(recipe.folderCount) folders"
        }
    }
}
