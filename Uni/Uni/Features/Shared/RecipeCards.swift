import SwiftUI

/// How recipes are laid out everywhere. A profile setting, stored under
/// `storageKey`.
enum RecipeViewMode: String, CaseIterable, Identifiable {
    case gallery
    case list

    static let storageKey = "recipeViewMode"

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .gallery: "square.grid.2x2"
        case .list: "rectangle.grid.1x2"
        }
    }

    var title: String {
        switch self {
        case .gallery: "Gallery"
        case .list: "List"
        }
    }
}

/// A recipe in the gallery: its cover, title, and source site when it has
/// one. Anything layered on the cover, like a selection check or a delete
/// button, goes in `accessory`, which spans the cover.
struct RecipeCard<Accessory: View>: View {
    @Environment(\.recipeGathering) private var gathering

    private let recipe: Recipe
    private let coverRefreshID: UUID
    private let zoomNamespace: Namespace.ID?
    private let coverZoom: CoverZoomSource?
    private let accessory: Accessory

    /// - Parameters:
    ///   - zoomNamespace: opens the recipe with the system zoom from this cover.
    ///   - coverZoom: reports the cover's frame so the recipe zoom can grow
    ///     out of it and back.
    init(
        recipe: Recipe,
        coverRefreshID: UUID,
        zoomNamespace: Namespace.ID? = nil,
        coverZoom: CoverZoomSource? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.recipe = recipe
        self.coverRefreshID = coverRefreshID
        self.zoomNamespace = zoomNamespace
        self.coverZoom = coverZoom
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RecipeCoverImage(
                path: recipe.coverPath,
                refreshID: coverRefreshID,
                contentMode: .fit,
                placeholderTitle: recipe.displayTitle,
                placeholderAspectRatio: 1
            )
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
            .gatherLanding(recipe.id, in: gathering)
            .overlay { accessory }
            .zoomSource(id: recipe.id, in: zoomNamespace)
            .coverZoomSource(coverZoom)

            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.displayTitle)
                    .uniText(UniFont.cardTitle)
                    .lineLimit(2)

                if let sourceHost = recipe.sourceHost {
                    Text(sourceHost)
                        .uniText(UniFont.cardMeta)
                        .lineLimit(1)
                }
            }
            .padding(.top, UniSpace.s2)
            .padding(.horizontal, UniSpace.s1)
            .opacity(gathering?.hidesSurroundings == true ? 0 : 1)
        }
        .opacity(gathering?.hidesSurroundings == true && gathering?.isFlying(recipe.id) == false ? 0 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension RecipeCard where Accessory == EmptyView {
    init(
        recipe: Recipe,
        coverRefreshID: UUID,
        zoomNamespace: Namespace.ID? = nil,
        coverZoom: CoverZoomSource? = nil
    ) {
        self.init(
            recipe: recipe,
            coverRefreshID: coverRefreshID,
            zoomNamespace: zoomNamespace,
            coverZoom: coverZoom
        ) {
            EmptyView()
        }
    }
}

/// A recipe as a list row: a square thumbnail, title, and source site.
/// `accessory` spans the thumbnail.
struct RecipeCardRow<Accessory: View>: View {
    @Environment(\.recipeGathering) private var gathering

    private let recipe: Recipe
    private let coverRefreshID: UUID
    private let accessory: Accessory

    private let thumbnailSide: CGFloat = 56

    init(recipe: Recipe, coverRefreshID: UUID, @ViewBuilder accessory: () -> Accessory) {
        self.recipe = recipe
        self.coverRefreshID = coverRefreshID
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: UniSpace.s3) {
            RecipeCoverImage(path: recipe.coverPath, refreshID: coverRefreshID)
                .frame(width: thumbnailSide, height: thumbnailSide)
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
                .gatherLanding(recipe.id, in: gathering)
                .overlay { accessory }

            VStack(alignment: .leading, spacing: UniSpace.s1) {
                Text(recipe.displayTitle)
                    .uniText(UniFont.rowTitle)
                    .lineLimit(1)

                if let sourceHost = recipe.sourceHost {
                    Text(sourceHost)
                        .uniText(UniFont.meta)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(gathering?.hidesSurroundings == true ? 0 : 1)
        }
        .opacity(gathering?.hidesSurroundings == true && gathering?.isFlying(recipe.id) == false ? 0 : 1)
        .padding(.vertical, UniSpace.s4)
        .padding(.horizontal, UniSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(UniColor.hairline)
                .frame(height: 1)
                .padding(.leading, UniSpace.s5 + thumbnailSide + UniSpace.s3)
                .padding(.trailing, UniSpace.s5)
                .opacity(gathering?.hidesSurroundings == true ? 0 : 1)
        }
    }
}

extension RecipeCardRow where Accessory == EmptyView {
    init(recipe: Recipe, coverRefreshID: UUID) {
        self.init(recipe: recipe, coverRefreshID: coverRefreshID) { EmptyView() }
    }
}

/// Recipe cards in the gallery's masonry columns. Each opens its recipe with
/// the recipe zoom; with a `selection`, tapping picks it instead.
struct RecipeMasonry: View {
    let recipes: [Recipe]
    let store: RecipeStore
    var allowsDragging = false
    var selection: Binding<Set<Recipe.ID>>? = nil
    @Environment(\.openRecipeFromCover) private var openRecipeFromCover
    @Namespace private var zoomNamespace
    @State private var galleryID = UUID()

    var body: some View {
        MasonryLayout {
            ForEach(recipes) { recipe in
                if let selection {
                    RecipeSelectionButton(recipeID: recipe.id, selection: selection) { isSelected in
                        RecipeCard(recipe: recipe, coverRefreshID: store.coverRefreshID(for: recipe.id)) {
                            RecipeSelectionAccessory(isSelected: isSelected)
                        }
                    }
                } else {
                    link(for: recipe)
                        .recipeDraggable(recipe, enabled: allowsDragging) {
                            RecipeCard(recipe: recipe, coverRefreshID: store.coverRefreshID(for: recipe.id))
                                .frame(width: GalleryLayoutMetrics.targetColumnWidth)
                                .padding(UniSpace.s2)
                                .background(UniColor.canvas)
                        }
                }
            }
        }
        .padding(.horizontal, GalleryLayoutMetrics.bezel)
    }

    /// Inside a stack that runs the recipe zoom, the cover opens its recipe
    /// over the gallery. Elsewhere, like the Drafts sheet, it pushes with the
    /// system zoom.
    @ViewBuilder
    private func link(for recipe: Recipe) -> some View {
        if let openRecipeFromCover {
            let source = CoverZoomSource(galleryID: galleryID, recipeID: recipe.id)
            UniTileButton {
                openRecipeFromCover(recipe, source)
            } label: {
                RecipeCard(
                    recipe: recipe,
                    coverRefreshID: store.coverRefreshID(for: recipe.id),
                    coverZoom: source
                )
            }
        } else {
            UniTileLink {
                RecipeDetailView(store: store, recipe: recipe)
                    .zoomDestination(id: recipe.id, in: zoomNamespace)
            } label: {
                RecipeCard(
                    recipe: recipe,
                    coverRefreshID: store.coverRefreshID(for: recipe.id),
                    zoomNamespace: zoomNamespace
                )
            }
        }
    }
}

/// Recipe rows in a list; the list counterpart to `RecipeMasonry`.
struct RecipeRowList: View {
    let recipes: [Recipe]
    let store: RecipeStore
    var allowsDragging = false
    var selection: Binding<Set<Recipe.ID>>? = nil

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(recipes) { recipe in
                if let selection {
                    RecipeSelectionButton(recipeID: recipe.id, selection: selection) { isSelected in
                        RecipeCardRow(recipe: recipe, coverRefreshID: store.coverRefreshID(for: recipe.id)) {
                            RecipeSelectionAccessory(isSelected: isSelected, isCompact: true)
                        }
                    }
                } else {
                    UniTileLink {
                        RecipeDetailView(store: store, recipe: recipe)
                    } label: {
                        RecipeCardRow(recipe: recipe, coverRefreshID: store.coverRefreshID(for: recipe.id))
                    }
                    .recipeDraggable(recipe, enabled: allowsDragging) {
                        RecipeCardRow(recipe: recipe, coverRefreshID: store.coverRefreshID(for: recipe.id))
                            .frame(width: 280)
                            .background(UniColor.canvas)
                    }
                }
            }
        }
    }
}

private extension View {
    /// Lets a recipe be dragged onto a folder, showing `preview` under the
    /// finger.
    @ViewBuilder
    func recipeDraggable<Preview: View>(
        _ recipe: Recipe,
        enabled: Bool,
        @ViewBuilder preview: () -> Preview
    ) -> some View {
        if enabled {
            draggable(recipe.id.uuidString, preview: preview)
        } else {
            self
        }
    }
}

/// The selection look on a cover: a check in the corner and, once picked,
/// a border. `isCompact` sizes it for a list thumbnail.
struct RecipeSelectionAccessory: View {
    let isSelected: Bool
    var isCompact = false

    var body: some View {
        RoundedRectangle(cornerRadius: UniRadius.md)
            .strokeBorder(UniColor.selected, lineWidth: isCompact ? 2 : 3)
            .opacity(isSelected ? 1 : 0)
            .overlay(alignment: .bottomTrailing) {
                RecipeSelectionMark(isSelected: isSelected, size: isCompact ? 20 : 24)
                    .padding(isCompact ? 0 : UniSpace.s2)
                    .offset(x: isCompact ? 4 : 0, y: isCompact ? 4 : 0)
            }
            .animation(UniMotion.standard, value: isSelected)
            .allowsHitTesting(false)
    }
}

/// Toggles a recipe in or out of a selection, with a selection tick.
struct RecipeSelectionButton<Label: View>: View {
    let recipeID: Recipe.ID
    @Binding var selection: Set<Recipe.ID>
    @ViewBuilder let label: (Bool) -> Label

    var body: some View {
        let isSelected = selection.contains(recipeID)
        Button {
            if isSelected {
                selection.remove(recipeID)
            } else {
                selection.insert(recipeID)
            }
        } label: {
            label(isSelected)
                .animation(UniMotion.standard, value: isSelected)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The check over a recipe cover while picking recipes.
struct RecipeSelectionMark: View {
    let isSelected: Bool
    var size: CGFloat = 24

    var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? UniColor.selected : Color.black.opacity(0.25))
            Circle()
                .strokeBorder(.white, lineWidth: 1.5)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
        .accessibilityHidden(true)
    }
}
