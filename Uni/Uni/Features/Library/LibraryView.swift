import SwiftUI

struct LibraryView: View {
    @State private var path = NavigationPath()
    @State private var showsNewFolder = false
    @State private var newFolderName = ""
    @State private var folderError: String?
    @State private var viewMode: RecipeViewMode = .list
    @State private var selectedFolderID: Folder.ID?
    @State private var showsTopBar = true
    @State private var newRecipeTaps = 0

    let store: RecipeStore
    let onNewRecipe: () -> Void

    private let topBarHeight: CGFloat = 52
    private let tagBarHeight: CGFloat = 40
    private let logoGlyphHeight: CGFloat = 24
    /// How far the cook scrolls before the top bar tucks away.
    private let topBarThreshold: CGFloat = 64
    private static let scrollSpace = "kitchenScroll"

    var body: some View {
        NavigationStack(path: $path) {
            content
                .toolbar(.hidden, for: .navigationBar)
                .uniCanvasBackground()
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
                        Color.clear.frame(height: topBarHeight + tagBarHeight)

                        folderStrip

                        if visibleRecipes.isEmpty && activeFolderID != nil {
                            ContentUnavailableView(
                                "Nothing here yet",
                                systemImage: "folder",
                                description: Text("Drop recipes onto this folder to file them.")
                            )
                            .padding(.top, UniSpace.s10)
                        } else if visibleRecipes.isEmpty {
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
                                    recipes: visibleRecipes,
                                    store: store,
                                    foldersForRecipe: folders(for:),
                                    allowsDragging: true
                                )
                            case .list:
                                RecipeRows(
                                    recipes: visibleRecipes,
                                    store: store,
                                    foldersForRecipe: folders(for:),
                                    allowsDragging: true
                                )
                            }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        -geometry.frame(in: .named(Self.scrollSpace)).minY
                    } action: { offset in
                        updateTopBar(forScrollOffset: offset)
                    }
                }
                .coordinateSpace(.named(Self.scrollSpace))
                .refreshable { await store.load() }
                .dockScrollTracking()

                pinnedHeader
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

    /// The top bar and tag bar stay pinned together until the cook scrolls
    /// past the threshold; then the top bar slides up out of view and only
    /// the tags stay. Scrolling back above the threshold brings it back.
    private var pinnedHeader: some View {
        VStack(spacing: 0) {
            if showsTopBar {
                topBar.transition(.move(edge: .top).combined(with: .opacity))
            }
            tagBar
        }
        .clipped()
        .background(UniColor.canvas.ignoresSafeArea(edges: .top))
    }

    private var topBar: some View {
        HStack(spacing: UniSpace.s3) {
            logo

            Spacer(minLength: UniSpace.s2)

            RecipeViewToggle(mode: $viewMode)

            Button {
                newRecipeTaps += 1
                onNewRecipe()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(UniColor.terracotta)
                    .symbolEffect(.bounce, value: newRecipeTaps)
                    .frame(width: logoGlyphHeight + 8, height: logoGlyphHeight + 8)
                    .contentShape(Circle())
            }
            .buttonStyle(.uniPressable)
            .sensoryFeedback(.impact(weight: .light), trigger: newRecipeTaps)
            .accessibilityLabel("New recipe")
        }
        .frame(height: topBarHeight)
        .padding(.horizontal, UniSpace.s4)
    }

    /// The logo artwork sits inside wide margins; trim the layout box to
    /// the glyph so it lines up with the controls and the tags.
    private var logo: some View {
        let scale = logoGlyphHeight / (459 - 154)
        return Image("UniLogo")
            .resizable()
            .scaledToFit()
            .frame(width: 1024 * scale, height: 608 * scale)
            .padding(EdgeInsets(
                top: -154 * scale,
                leading: -212 * scale,
                bottom: -(608 - 459) * scale,
                trailing: -(1024 - 812) * scale
            ))
            .accessibilityLabel("Uni")
    }

    /// Folders as tags. Picking one narrows the recipes below to it.
    private var tagBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: UniSpace.s2) {
                tag("All", folderID: nil)
                ForEach(store.folders) { folder in
                    tag(folder.name, folderID: folder.id)
                }
            }
            .padding(.horizontal, UniSpace.s4)
        }
        // The dock's bottom margin is meant for the page, not this strip.
        .contentMargins(.bottom, 0, for: .scrollContent)
        .frame(height: tagBarHeight)
    }

    private func tag(_ title: String, folderID: Folder.ID?) -> some View {
        let isSelected = activeFolderID == folderID
        return Button {
            withAnimation(UniMotion.standard) { selectedFolderID = folderID }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isSelected ? UniColor.ink1 : UniColor.ink2)
                .lineLimit(1)
                .padding(.horizontal, UniSpace.s3)
                .frame(height: 26)
                .background(
                    isSelected ? UniColor.selectionHighlight : .clear,
                    in: Capsule()
                )
                .overlay {
                    Capsule().strokeBorder(
                        isSelected ? UniColor.selectionHighlight : UniColor.hairlineStrong,
                        lineWidth: 1
                    )
                }
        }
        .buttonStyle(.uniPressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func updateTopBar(forScrollOffset offset: CGFloat) {
        let shows = offset < topBarThreshold
        guard shows != showsTopBar else { return }
        withAnimation(UniMotion.reveal) { showsTopBar = shows }
    }

    /// The selected folder, or nil for all recipes. Falls back to all when
    /// the selected folder has been deleted.
    private var activeFolderID: Folder.ID? {
        guard let selectedFolderID,
              store.folders.contains(where: { $0.id == selectedFolderID })
        else { return nil }
        return selectedFolderID
    }

    private var visibleRecipes: [Recipe] {
        let published = store.recipes.filter { $0.status == .published }
        guard let activeFolderID else { return published }
        return published.filter { $0.folderIDs.contains(activeFolderID) }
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
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 32, height: 24, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("All folders")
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
