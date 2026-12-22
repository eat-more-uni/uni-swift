import SwiftUI

struct LibraryView: View {
    @State private var path = NavigationPath()
    @State private var showsNewFolder = false
    @State private var newFolderName = ""
    @State private var newFolderError: String?
    @State private var isCreatingFolder = false
    @State private var folderError: String?
    @AppStorage(RecipeViewMode.storageKey) private var viewMode: RecipeViewMode = .gallery
    @State private var selectedTag: String?
    @State private var isSearching = false
    @State private var showsSearchOutline = false
    @State private var searchText = ""
    @State private var selectedSearchTags: [String] = []
    @State private var showsTopBar = true
    @Namespace private var folderZoom
    @State private var coverZoom = CoverZoomCoordinator()
    @Environment(UniDockOverride.self) private var dockOverride: UniDockOverride?
    @Environment(\.eligibleSocialAccountID) private var socialAccountID

    let store: RecipeStore
    let onNewRecipe: () -> Void

    private let tagBarHeight: CGFloat = 40
    private let logoGlyphHeight: CGFloat = 24
    /// How far the cook scrolls before the top bar tucks away.
    private let topBarThreshold: CGFloat = 64
    private static let scrollSpace = "kitchenScroll"

    var body: some View {
        NavigationStack(path: $path) {
            UniScreen(empty: loadFailure) {
                EmptyView()
            } content: {
                content
            }
                .coverZoomGallery(coverZoom)
                .navigationDestination(for: FolderListRoute.self) { _ in
                    FolderListView(store: store, zoomNamespace: folderZoom) { route in
                        path.append(route)
                    }
                }
                .navigationDestination(for: Folder.self) { folder in
                    FolderDetailView(store: store, folder: folder)
                }
                .navigationDestination(for: FolderZoomRoute.self) { route in
                    FolderDetailView(store: store, folder: route.folder)
                        .zoomDestination(id: route.sourceID, in: folderZoom)
                }
                .navigationDestination(for: RecipeSearchRoute.self) { route in
                    if let recipe = store.recipes.first(where: { $0.id == route.recipeID }) {
                        RecipeDetailView(store: store, recipe: recipe)
                    }
                }
        }
        .coverZoomStage(coverZoom, store: store)
        .onAppear { coverZoom.dock = dockOverride }
        .uniPanel(isPresented: $showsNewFolder, title: "New folder") { dismiss in
            FolderCreationPanel(
                name: $newFolderName,
                errorMessage: newFolderError,
                isCreating: isCreatingFolder,
                create: { createFolder(dismiss) },
                cancel: dismiss
            )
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
                        Color.clear.frame(height: pinnedHeaderHeight)

                        folderStrip

                        sectionHeading("Recipes")
                            .padding(.horizontal, UniSpace.s4)
                            .padding(.top, UniSpace.s8)
                            .padding(.bottom, UniSpace.s4)

                        recipes
                            .uniEmptyState(emptyRecipes, when: visibleRecipes.isEmpty)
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

                if isSearching {
                    searchDropdown
                        .padding(.horizontal, UniSpace.s4)
                        .padding(.top, UniTopBarMetrics.height + UniSpace.s1)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(2)
                }
            }
        case .offline, .failed:
            EmptyView()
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
            if !isSearching {
                logo
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            Spacer(minLength: isSearching ? 0 : UniSpace.s2)
            searchControl
                .frame(maxWidth: isSearching ? .infinity : nil)
                .frame(width: isSearching ? nil : 36)
            UniIconButton("New recipe", systemImage: "plus", action: onNewRecipe)
                .accessibilityIdentifier("library-new-recipe")
        }
        .frame(height: UniTopBarMetrics.height)
        .padding(.horizontal, UniSpace.s4)
        .animation(UniMotion.glide, value: isSearching)
    }

    private var searchControl: some View {
        HStack(spacing: UniSpace.s2) {
            if isSearching {
                searchIcon.accessibilityHidden(true)
            } else {
                Button(action: beginSearch) { searchIcon }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Search Kitchen")
            }

            if isSearching {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: UniSpace.s1) {
                        ForEach(selectedSearchTags, id: \.self) { tag in
                            searchTag(tag)
                        }
                        BackspaceTextField(
                            text: $searchText,
                            placeholder: "Search your kitchen",
                            onDeleteBackward: deleteLastSearchTag
                        )
                            .frame(minWidth: selectedSearchTags.isEmpty ? 150 : 110)
                    }
                }
                .contentMargins(0, for: .scrollContent)

                Button {
                    if searchText.isEmpty, selectedSearchTags.isEmpty {
                        closeSearch()
                    } else {
                        searchText = ""
                        selectedSearchTags = []
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(UniColor.ink3)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    searchText.isEmpty && selectedSearchTags.isEmpty
                        ? "Close search"
                        : "Clear search"
                )
            }
        }
        .padding(.horizontal, UniSpace.s2)
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .contentShape(RoundedRectangle(cornerRadius: UniRadius.md))
        .onTapGesture {
            if !isSearching { beginSearch() }
        }
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.md)
                .strokeBorder(UniColor.canvasInverse, lineWidth: 1)
                .opacity(isSearching || showsSearchOutline ? 1 : 0)
        }
    }

    private var searchIcon: some View {
        Image(systemName: "magnifyingglass")
            .font(.system(size: 16))
            .foregroundStyle(UniColor.ink3)
    }

    private func searchTag(_ tag: String) -> some View {
        HStack(spacing: 2) {
            Text(tag)
                .uniText(UniFont.meta)
                .lineLimit(1)
            Button { removeSearchTag(tag) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove tag \(tag)")
        }
        .padding(.leading, UniSpace.s2)
        .padding(.trailing, 4)
        .frame(height: 24)
        .background(UniColor.surfaceWarm2, in: Capsule())
    }

    private var searchDropdown: some View {
        KitchenSearchDropdown(
            query: searchText,
            selectedTags: selectedSearchTags,
            recipes: store.recipes,
            availableTags: allTags,
            coverRefreshID: store.coverRefreshID(for:),
            selectTag: addSearchTag,
            openRecipe: openSearchRecipe
        )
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

    /// The cook's most-used tags. Picking one narrows the recipes below to it.
    private var tagBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: UniSpace.s2) {
                tag("All", value: nil)
                ForEach(topTags, id: \.self) { value in
                    tag(value, value: value)
                }
            }
            .padding(.horizontal, UniSpace.s4)
        }
        // The dock's bottom margin is meant for the page, not this strip.
        .contentMargins(.bottom, 0, for: .scrollContent)
        .frame(height: tagBarHeight)
        .dockSwipeExcluded()
    }

    private func tag(_ title: String, value: String?) -> some View {
        UniTagChip(title: title, isSelected: activeTag == value) {
            withAnimation(UniMotion.standard) { selectedTag = value }
        }
    }

    private func updateTopBar(forScrollOffset offset: CGFloat) {
        guard !isSearching else { return }
        let shows = offset < topBarThreshold
        guard shows != showsTopBar else { return }
        withAnimation(UniMotion.reveal) { showsTopBar = shows }
    }

    private var topTags: [String] {
        store.topTags()
    }

    private var allTags: [String] {
        store.topTags(limit: .max)
    }

    private var pinnedHeaderHeight: CGFloat {
        UniTopBarMetrics.height + tagBarHeight
    }

    private func beginSearch() {
        guard !isSearching, !showsSearchOutline else { return }
        showsTopBar = true
        withAnimation(.easeIn(duration: 0.1)) { showsSearchOutline = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            withAnimation(UniMotion.glide) { isSearching = true }
        }
    }

    private func closeSearch() {
        searchText = ""
        selectedSearchTags = []
        withAnimation(UniMotion.glide) { isSearching = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            withAnimation(.easeOut(duration: 0.1)) { showsSearchOutline = false }
        }
    }

    private func addSearchTag(_ tag: String) {
        guard !selectedSearchTags.contains(where: {
            $0.caseInsensitiveCompare(tag) == .orderedSame
        }) else { return }
        selectedSearchTags.append(tag)
        searchText = ""
    }

    private func removeSearchTag(_ tag: String) {
        selectedSearchTags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    private func deleteLastSearchTag() {
        guard searchText.isEmpty, !selectedSearchTags.isEmpty else { return }
        selectedSearchTags.removeLast()
    }

    private func openSearchRecipe(_ recipe: Recipe) {
        closeSearch()
        path.append(RecipeSearchRoute(recipeID: recipe.id))
    }

    /// Falls back to all recipes when an edit removes a selected top tag.
    private var activeTag: String? {
        guard let selectedTag else { return nil }
        return topTags.first {
            $0.caseInsensitiveCompare(selectedTag) == .orderedSame
        }
    }

    private var visibleRecipes: [Recipe] {
        let published = store.recipes.filter { $0.status == .published }
        guard let activeTag else { return published }
        return published.filter { recipe in
            recipe.tags.contains { $0.caseInsensitiveCompare(activeTag) == .orderedSame }
        }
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
                if socialAccountID != nil {
                    NavigationLink {
                        SocialAccessBoundary { SavedSocialRecipesView() }
                    } label: {
                        Label("Saved", systemImage: "bookmark")
                            .uniText(UniFont.label)
                            .padding(.vertical, UniSpace.s2)
                    }
                    .buttonStyle(.plain)
                }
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
                        newFolderError = nil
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

    private func createFolder(_ dismiss: @escaping () -> Void) {
        let name = newFolderName
        Task {
            isCreatingFolder = true
            defer { isCreatingFolder = false }
            do {
                try await store.createFolder(named: name)
                dismiss()
            } catch {
                newFolderError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private var recipes: some View {
        switch viewMode {
        case .gallery:
            RecipeMasonry(
                recipes: visibleRecipes,
                store: store,
                allowsDragging: true
            )
        case .list:
            RecipeRowList(
                recipes: visibleRecipes,
                store: store,
                allowsDragging: true
            )
        }
    }

    private var emptyRecipes: UniEmptyState {
        if let activeTag {
            UniEmptyState(
                title: "Nothing here yet",
                message: "No published recipes have the \(activeTag) tag.",
                systemImage: "tag"
            )
        } else {
            UniEmptyState(
                title: "No recipes yet",
                message: "Create a recipe to start your kitchen.",
                systemImage: "book.closed",
                action: .init(title: "New recipe", perform: onNewRecipe),
                mascot: .init(entrance: .wave)
            )
        }
    }

    /// What Kitchen says when the library can't load.
    private var loadFailure: UniEmptyState? {
        let retry = UniEmptyState.Action(title: "Try again") { Task { await store.load() } }
        switch store.loadState {
        case .offline:
            return UniEmptyState(
                title: "You're offline",
                message: "Check your connection and try again.",
                systemImage: "wifi.slash",
                action: retry,
                mascot: .init(entrance: .retry)
            )
        case .failed(let error):
            return UniEmptyState(
                title: "Couldn't load recipes",
                message: error.localizedDescription,
                systemImage: "exclamationmark.triangle",
                action: retry,
                mascot: .init(entrance: .retry)
            )
        default:
            return nil
        }
    }
}

/// Pushes the full folder screen from Kitchen's strip.
struct FolderListRoute: Hashable {}

struct RecipeSearchRoute: Hashable {
    let recipeID: UUID
}

/// Opens a folder by zooming out of its cover, in Kitchen's folder row
/// (upright) or in all folders (on its side).
struct FolderZoomRoute: Hashable {
    let folder: Folder
    let coverShape: FolderTileShape

    /// Each cover is its own zoom source, so a folder showing in both places
    /// zooms from the one that was tapped.
    var sourceID: String { "\(folder.id.uuidString)-\(coverShape)" }
}
