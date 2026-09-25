import SwiftUI

struct LibraryView: View {
    @Environment(DockScrollState.self) private var dockScroll
    @State private var path = NavigationPath()
    @State private var showsNewFolder = false
    @State private var newFolderName = ""
    @State private var folderError: String?
    @State private var viewMode: RecipeViewMode = .list

    let store: RecipeStore
    let onNewRecipe: () -> Void

    private let headerHeight: CGFloat = 52

    var body: some View {
        NavigationStack(path: $path) {
            content
                .toolbar(.hidden, for: .navigationBar)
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
            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: headerHeight)

                        folderStrip

                        if store.recipes.isEmpty {
                            ContentUnavailableView {
                                Label("No recipes yet", systemImage: "book.closed")
                            } description: {
                                Text("Create a recipe to start your kitchen.")
                            } actions: {
                                Button("New recipe", action: onNewRecipe)
                                    .buttonStyle(.borderedProminent)
                            }
                            .padding(.top, UniSpace.s10)
                        } else {
                            switch viewMode {
                            case .gallery:
                                RecipeGrid(
                                    recipes: store.recipes,
                                    store: store,
                                    foldersForRecipe: folders(for:),
                                    allowsDragging: true
                                )
                            case .list:
                                RecipeRows(
                                    recipes: store.recipes,
                                    store: store,
                                    foldersForRecipe: folders(for:),
                                    allowsDragging: true
                                )
                            }
                        }
                    }
                }
                .refreshable { await store.load() }
                .dockScrollTracking()

                libraryHeader
                    .offset(y: -headerHeight * dockScroll.compactness)
                    .animation(UniMotion.standard, value: dockScroll.compactness)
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

    private var libraryHeader: some View {
        HStack(spacing: UniSpace.s3) {
            Image("UniLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 52, height: 32)
                .accessibilityLabel("Uni")

            Spacer(minLength: UniSpace.s2)

            RecipeViewToggle(mode: $viewMode)

            Button(action: onNewRecipe) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(UniColor.terracotta)
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.uniPressable)
            .uniFloatingGlass(in: Circle(), prominence: .subtle)
            .accessibilityLabel("New recipe")
        }
        .frame(height: headerHeight)
        .padding(.horizontal, UniSpace.s3)
        .background(UniColor.canvas)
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
