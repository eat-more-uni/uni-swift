import SwiftUI

struct LibraryView: View {
    @State private var filter = LibraryRecipeFilter.all
    // Bridge until Stage 2 puts folders at the top of Kitchen.
    @State private var showsFolders = false

    let store: RecipeStore
    let onNewRecipe: () -> Void

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Kitchen")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Folders") { showsFolders = true }
                    }
                }
        }
        .sheet(isPresented: $showsFolders) {
            FolderListView(store: store)
        }
        .task { await store.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch store.loadState {
        case .idle, .loading:
            ProgressView("Loading recipes")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            List {
                filterBar
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)

                if filteredRecipes.isEmpty {
                    ContentUnavailableView {
                        Label(emptyTitle, systemImage: "book.closed")
                    } description: {
                        Text(emptyDescription)
                    } actions: {
                        if store.recipes.isEmpty {
                            Button("New recipe", action: onNewRecipe)
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button("Show all recipes") { filter = .all }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(filteredRecipes) { recipe in
                        NavigationLink {
                            RecipeDetailView(store: store, recipe: recipe)
                        } label: {
                            RecipeRow(
                                recipe: recipe,
                                folders: folders(for: recipe),
                                coverRefreshID: store.coverRefreshID(for: recipe.id)
                            )
                        }
                    }
                }
            }
            .listStyle(.plain)
            .refreshable { await store.load() }
            .dockScrollTracking()
            .onChange(of: store.folders.map(\.id)) {
                if case .folder(let id) = filter,
                   !store.folders.contains(where: { $0.id == id }) {
                    filter = .all
                }
            }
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

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterButton("All", filter: .all)
                filterButton("Unfiled", filter: .unfiled)
                ForEach(store.folders) { folder in
                    filterButton(folder.name, filter: .folder(folder.id))
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
    }

    private func filterButton(
        _ title: String,
        filter option: LibraryRecipeFilter
    ) -> some View {
        Button(title) { filter = option }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                filter == option ? Color.accentColor : Color.secondary.opacity(0.15),
                in: Capsule()
            )
            .foregroundStyle(filter == option ? Color.white : Color.primary)
    }

    private var filteredRecipes: [Recipe] {
        store.recipes.filter(filter.includes)
    }

    private func folders(for recipe: Recipe) -> [Folder] {
        store.folders.filter { recipe.folderIDs.contains($0.id) }
    }

    private var emptyTitle: String {
        store.recipes.isEmpty ? "No recipes yet" : "No recipes here"
    }

    private var emptyDescription: String {
        store.recipes.isEmpty
            ? "Create a recipe to start your library."
            : "Choose another folder or assign a recipe here."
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
    let folders: [Folder]
    let coverRefreshID: UUID

    var body: some View {
        HStack(spacing: 12) {
            RecipeCoverImage(path: recipe.coverPath, refreshID: coverRefreshID)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 6) {
                Text(recipe.displayTitle)
                    .font(.headline)

                Text(recipe.status == .draft ? "Draft" : "Published")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(statusColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(statusColor)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        if folders.isEmpty {
                            folderChip("Unfiled")
                        } else {
                            ForEach(folders) { folder in
                                folderChip(folder.name)
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var statusColor: Color {
        recipe.status == .draft ? .orange : .green
    }

    private func folderChip(_ name: String) -> some View {
        Label(name, systemImage: "folder")
            .font(.caption2)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
    }
}

nonisolated enum LibraryRecipeFilter: Hashable {
    case all
    case unfiled
    case folder(UUID)

    func includes(_ recipe: Recipe) -> Bool {
        switch self {
        case .all:
            true
        case .unfiled:
            recipe.folderIDs.isEmpty
        case .folder(let id):
            recipe.folderIDs.contains(id)
        }
    }
}
