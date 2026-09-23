import SwiftUI

struct LibraryView: View {
    @State private var path = NavigationPath()
    @State private var showsNewFolder = false
    @State private var newFolderName = ""
    @State private var folderError: String?

    let store: RecipeStore
    let onNewRecipe: () -> Void

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Kitchen")
                .navigationDestination(for: FolderListRoute.self) { _ in
                    FolderListView(store: store)
                }
                .navigationDestination(for: Folder.self) { folder in
                    FolderDetailView(store: store, folder: folder)
                }
        }
        .alert("New folder", isPresented: $showsNewFolder) {
            TextField("Name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { createFolder() }
        } message: {
            Text("Name this folder.")
        }
        .alert("Folder error", isPresented: showsFolderError) {
            Button("OK") { folderError = nil }
        } message: {
            Text(folderError ?? "")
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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    folderStrip

                    if store.recipes.isEmpty {
                        ContentUnavailableView {
                            Label("No recipes yet", systemImage: "book.closed")
                        } description: {
                            Text("Create a recipe to start your kitchen.")
                        } actions: {
                            Button("New recipe", action: onNewRecipe)
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button("Show all recipes") { filter = .all }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, UniSpace.s10)
                    } else {
                        ForEach(store.recipes) { recipe in
                            recipeRow(recipe)

                            if recipe.id != store.recipes.last?.id {
                                Divider()
                                    .overlay(UniColor.hairline)
                                    .padding(.leading, 92)
                            }
                        }
                    }
                }
            }
            .refreshable { await store.load() }
            .dockScrollTracking()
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

    private func recipeRow(_ recipe: Recipe) -> some View {
        NavigationLink {
            RecipeDetailView(store: store, recipe: recipe)
        } label: {
            RecipeRow(
                recipe: recipe,
                folders: folders(for: recipe),
                coverRefreshID: store.coverRefreshID(for: recipe.id)
            )
            .padding(.horizontal, UniSpace.s4)
            .padding(.vertical, UniSpace.s2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(recipe.id.uuidString) {
            RecipeRow(
                recipe: recipe,
                folders: [],
                coverRefreshID: store.coverRefreshID(for: recipe.id)
            )
            .frame(width: 240, alignment: .leading)
            .padding(UniSpace.s2)
            .background(UniColor.surfaceWarm)
        }
    }

    /// Folders across the top of Kitchen. Each tile files a recipe dropped
    /// onto it; the strip ends with a tile that makes a new folder.
    private var folderStrip: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            HStack {
                Text("Folders")
                    .uniText(UniFont.overline)
                Spacer()
                NavigationLink(value: FolderListRoute()) {
                    Text("All folders")
                        .uniText(UniFont.label)
                }
            }
            .padding(.horizontal, UniSpace.s4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: UniSpace.s3) {
                    ForEach(store.folders) { folder in
                        // Opened by tap rather than a NavigationLink: a
                        // button around the tile would swallow the drop.
                        FolderTile(
                            folder: folder,
                            recipes: store.recipes,
                            coverRefreshID: store.coverRefreshID(for:)
                        ) { recipes in
                            file(recipes, into: folder)
                        }
                        .onTapGesture { path.append(folder) }
                    }

                    NewFolderTile {
                        newFolderName = ""
                        showsNewFolder = true
                    }
                }
                .padding(.horizontal, UniSpace.s4)
                // Room for a tile to grow when a recipe hovers over it; the
                // scroll view would otherwise clip the highlight.
                .padding(.vertical, UniSpace.s1)
            }
        }
        .padding(.vertical, UniSpace.s3)
    }

    private var showsFolderError: Binding<Bool> {
        Binding(
            get: { folderError != nil },
            set: { if !$0 { folderError = nil } }
        )
    }

    private func folders(for recipe: Recipe) -> [Folder] {
        store.folders.filter { recipe.folderIDs.contains($0.id) }
    }

    private func file(_ recipes: [Recipe], into folder: Folder) {
        Task {
            do {
                for recipe in recipes {
                    try await store.setFolder(folder.id, for: recipe.id, assigned: true)
                }
            } catch {
                folderError = error.localizedDescription
            }
        }
    }

    private func createFolder() {
        let name = newFolderName
        Task {
            do {
                try await store.createFolder(named: name)
            } catch {
                folderError = error.localizedDescription
            }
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

/// Pushes the full folder screen from Kitchen's strip.
struct FolderListRoute: Hashable {}

struct RecipeRow: View {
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
