import SwiftUI

/// What a folder tile shows and what dropping onto it would do. Kept apart
/// from the view so both are testable without a store.
enum FolderPreview {
    /// Covers of the folder's members, newest first, for the tile's mosaic.
    static let mosaicCount = 3

    static func coverPaths(
        of folder: Folder,
        in recipes: [Recipe],
        limit: Int = mosaicCount
    ) -> [String] {
        coverRecipes(of: folder, in: recipes, limit: limit).compactMap(\.coverPath)
    }

    /// The members whose covers fill the mosaic, in mosaic order.
    static func coverRecipes(
        of folder: Folder,
        in recipes: [Recipe],
        limit: Int = mosaicCount
    ) -> [Recipe] {
        Array(members(of: folder, in: recipes).filter { $0.coverPath != nil }.prefix(limit))
    }

    static func memberCount(of folder: Folder, in recipes: [Recipe]) -> Int {
        members(of: folder, in: recipes).count
    }

    static func members(of folder: Folder, in recipes: [Recipe]) -> [Recipe] {
        recipes.filter { $0.status == .published && $0.folderIDs.contains(folder.id) }
    }

    /// Recipes a drop would actually file. Drags carry recipe ids as plain
    /// text, so unknown ids and ones already in the folder are dropped.
    static func recipesToFile(
        ids: [String],
        from recipes: [Recipe],
        into folder: Folder
    ) -> [Recipe] {
        let dropped = ids.compactMap { id in
            recipes.first { $0.id.uuidString == id }
        }
        return dropped.filter { $0.status == .published && !$0.folderIDs.contains(folder.id) }
    }
}

/// Folder covers are near-golden rectangles. Kitchen's strip stands them upright;
/// the all folders grid lays them on their side.
enum FolderTileShape: Hashable {
    case portrait
    case landscape

    static let goldenRatio: CGFloat = (1 + 5.squareRoot()) / 2
    /// Long edge over short edge: a touch squatter than golden, so covers
    /// don't read as strips. The mosaic inside still splits on the golden
    /// ratio.
    static let edgeRatio: CGFloat = goldenRatio * 0.9
    static let portraitWidth: CGFloat = 86

    /// Width over height.
    var aspectRatio: CGFloat {
        switch self {
        case .portrait: 1 / Self.edgeRatio
        case .landscape: Self.edgeRatio
        }
    }
}

/// A folder's cover, its name beneath, and a drop target for filing a
/// recipe by dragging it here. The recipe count sits in the corner.
struct FolderTile: View {
    let folder: Folder
    let recipes: [Recipe]
    var shape: FolderTileShape = .portrait
    /// Makes the cover the source of a zoom into this folder.
    var zoomNamespace: Namespace.ID? = nil
    /// Set where folders are picked: a `selected` border and check on the
    /// cover.
    var isSelected: Bool? = nil
    let coverRefreshID: (UUID) -> UUID
    let onDrop: ([Recipe]) -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            FolderCoverMosaic(
                shape: shape,
                paths: FolderPreview.coverPaths(of: folder, in: recipes),
                refreshID: refreshID(for:)
            )
            .overlay { countBadge }
            .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
            .overlay {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .strokeBorder(
                        isTargeted ? UniColor.active : UniColor.hairline,
                        lineWidth: isTargeted ? 2 : 1
                    )
            }
            .overlay {
                if let isSelected {
                    RecipeSelectionAccessory(isSelected: isSelected)
                }
            }
            .zoomSource(id: FolderZoomRoute(folder: folder, coverShape: shape).sourceID, in: zoomNamespace)
            .scaleEffect(isTargeted ? 1.04 : 1)
            .animation(UniMotion.standard, value: isTargeted)

            Text(folder.name)
                .uniText(UniFont.label)
                .lineLimit(1)
        }
        .frame(width: shape == .portrait ? FolderTileShape.portraitWidth : nil, alignment: .leading)
        .frame(maxWidth: shape == .landscape ? .infinity : nil, alignment: .leading)
        .dropDestination(for: String.self) { ids, _ in
            let filing = FolderPreview.recipesToFile(
                ids: ids,
                from: recipes,
                into: folder
            )
            guard !filing.isEmpty else { return false }
            onDrop(filing)
            return true
        } isTargeted: { isTargeted = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(folder.name), \(memberSummary)")
        .accessibilityAddTraits(isSelected == true ? .isSelected : [])
    }

    private var memberCount: Int {
        FolderPreview.memberCount(of: folder, in: recipes)
    }

    private var memberSummary: String {
        memberCount == 1 ? "1 recipe" : "\(memberCount) recipes"
    }

    /// The count in the tile's bottom-right corner.
    private var countBadge: some View {
        Text("\(memberCount)")
            .font(UniFont.badge.font)
            .monospacedDigit()
            .foregroundStyle(UniColor.white)
            .padding(UniSpace.s2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .accessibilityHidden(true)
    }

    private func refreshID(for path: String) -> UUID {
        guard let recipe = recipes.first(where: { $0.coverPath == path }) else {
            return UUID()
        }
        return coverRefreshID(recipe.id)
    }
}

/// Three covers in a golden rectangle. The first takes the golden share of
/// the long side; the other two split what is left. Hairline gaps in the
/// canvas colour separate them.
private struct FolderCoverMosaic: View {
    let shape: FolderTileShape
    let paths: [String]
    let refreshID: (String) -> UUID

    private let gap: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            switch shape {
            case .portrait:
                let leadHeight = (size.height - gap) / FolderTileShape.goldenRatio
                VStack(spacing: gap) {
                    cell(0).frame(height: leadHeight)
                    HStack(spacing: gap) {
                        cell(1)
                        cell(2)
                    }
                }
            case .landscape:
                let leadWidth = (size.width - gap) / FolderTileShape.goldenRatio
                HStack(spacing: gap) {
                    cell(0).frame(width: leadWidth)
                    VStack(spacing: gap) {
                        cell(1)
                        cell(2)
                    }
                }
            }
        }
        .background(UniColor.canvas)
        .aspectRatio(shape.aspectRatio, contentMode: .fit)
    }

    /// The cover is an overlay on a flexible fill so a filled image can never
    /// push past its cell into the gaps.
    private func cell(_ index: Int) -> some View {
        UniColor.surfaceWarm2
            .overlay {
                if index < paths.count {
                    RecipeCoverImage(path: paths[index], refreshID: refreshID(paths[index]))
                }
            }
            .clipped()
    }
}

/// The tile at the end of Kitchen's strip that makes a new folder.
struct NewFolderTile: View {
    var shape: FolderTileShape = .portrait
    let action: () -> Void

    var body: some View {
        UniTileButton(action: action) {
            VStack(alignment: .leading, spacing: UniSpace.s2) {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .fill(UniColor.surfaceWarm)
                    .aspectRatio(shape.aspectRatio, contentMode: .fit)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(UniColor.active)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: UniRadius.md)
                            .strokeBorder(UniColor.hairline, lineWidth: 1)
                    }

                Text("New folder")
                    .uniText(UniFont.label)
                    .lineLimit(1)
            }
            .frame(
                width: shape == .portrait ? FolderTileShape.portraitWidth : nil,
                alignment: .leading
            )
            .frame(maxWidth: shape == .landscape ? .infinity : nil, alignment: .leading)
        }
    }
}

/// The golden mosaic's cell frames, as a layout other views can pin to.
/// Cell `index` of a portrait or landscape golden rectangle of `size`.
enum FolderMosaicGeometry {
    static let gap: CGFloat = 1

    static func cell(_ index: Int, of shape: FolderTileShape, in size: CGSize) -> CGRect {
        switch shape {
        case .portrait:
            let lead = (size.height - gap) / FolderTileShape.goldenRatio
            let half = (size.width - gap) / 2
            switch index {
            case 0: return CGRect(x: 0, y: 0, width: size.width, height: lead)
            case 1: return CGRect(x: 0, y: lead + gap, width: half, height: size.height - lead - gap)
            default: return CGRect(x: half + gap, y: lead + gap, width: half, height: size.height - lead - gap)
            }
        case .landscape:
            let lead = (size.width - gap) / FolderTileShape.goldenRatio
            let half = (size.height - gap) / 2
            switch index {
            case 0: return CGRect(x: 0, y: 0, width: lead, height: size.height)
            case 1: return CGRect(x: lead + gap, y: 0, width: size.width - lead - gap, height: half)
            default: return CGRect(x: lead + gap, y: half + gap, width: size.width - lead - gap, height: half)
            }
        }
    }
}
