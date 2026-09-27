import SwiftUI

struct LibraryView: View {
    @State private var path = NavigationPath()
    @State private var showsNewFolder = false
    @State private var newFolderName = ""
    @State private var folderError: String?
    @AppStorage(RecipeViewMode.storageKey) private var viewMode: RecipeViewMode = .gallery
    @State private var selectedFolderID: Folder.ID?
    @State private var showsTopBar = true
    @Namespace private var folderZoom

    let store: RecipeStore
    let onNewRecipe: () -> Void

    private let tagBarHeight: CGFloat = 40
    private let logoGlyphHeight: CGFloat = 24
    /// How far the cook scrolls before the top bar tucks away.
    private let topBarThreshold: CGFloat = 64
    private static let scrollSpace = "kitchenScroll"

    var body: some View {
        NavigationStack(path: $path) {
            content
                .dockSwipeNavigation()
                .toolbar(.hidden, for: .navigationBar)
                .uniCanvasBackground()
                .navigationDestination(for: FolderListRoute.self) { _ in
                    FolderListView(store: store, zoomNamespace: folderZoom) { route in
                        path.append(route)
                    }
                }
                .navigationDestination(for: Folder.self) { folder in
                    FolderDetailView(store: store, folder: folder)
                }
                .navigationDestination(for: FolderZoomRoute.self) { route in
                    FolderDetailView(
                        store: store,
                        folder: route.folder,
                        opensFrom: zoomsFolders ? route.coverShape : nil
                    )
                    .zoomDestination(id: route.sourceID, in: folderZoom)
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
                        Color.clear.frame(height: UniTopBarMetrics.height + tagBarHeight)

                        folderStrip

                        sectionHeading("Recipes")
                            .padding(.horizontal, UniSpace.s4)
                            .padding(.top, UniSpace.s8)
                            .padding(.bottom, UniSpace.s4)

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
        UniTopBar {
            logo
        } trailing: {
            UniIconButton("New recipe", systemImage: "plus", tint: UniColor.ink1, action: onNewRecipe)
        }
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
        .dockSwipeExcluded()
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

    /// Zoom navigation, and so the gathered opening, needs iOS 18.
    private var zoomsFolders: Bool {
        if #available(iOS 18, *) { true } else { false }
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .uniText(UniFont.section)
            .accessibilityAddTraits(.isHeader)
    }

    /// Folders across the top of Kitchen. Each tile files a recipe dropped
    /// onto it; the strip ends with a tile that makes a new folder.
    private var folderStrip: some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            HStack(alignment: .firstTextBaseline) {
                sectionHeading("Folders")
                Spacer()
                NavigationLink(value: FolderListRoute()) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(UniColor.gray)
                        .padding(.leading, UniSpace.s5)
                        .padding(.vertical, UniSpace.s2)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("All folders")
            }
            .padding(.horizontal, UniSpace.s4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: UniSpace.s4) {
                    ForEach(store.folders) { folder in
                        // Opened by tap rather than a NavigationLink: a
                        // button around the tile would swallow the drop.
                        FolderTile(
                            folder: folder,
                            recipes: store.recipes,
                            zoomNamespace: folderZoom,
                            coverRefreshID: store.coverRefreshID(for:)
                        ) { recipes in
                            file(recipes, into: folder)
                        }
                        .contractExpandTap {
                            path.append(FolderZoomRoute(folder: folder, coverShape: .portrait))
                        }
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
            .dockSwipeExcluded()
        }
        .padding(.top, UniSpace.s5)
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

/// Opens a folder by zooming out of its cover, in Kitchen's folder row
/// (upright) or in all folders (on its side).
struct FolderZoomRoute: Hashable {
    let folder: Folder
    let coverShape: FolderTileShape

    /// Each cover is its own zoom source, so a folder showing in both places
    /// zooms from the one that was tapped.
    var sourceID: String { "\(folder.id.uuidString)-\(coverShape)" }
}
