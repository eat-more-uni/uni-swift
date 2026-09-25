import SwiftUI

/// What a folder tile shows and what dropping onto it would do. Kept apart
/// from the view so both are testable without a store.
enum FolderPreview {
    /// Covers of the folder's members, newest first, for the tile's mosaic.
    static let mosaicCount = 4

    static func coverPaths(
        of folder: Folder,
        in recipes: [Recipe],
        limit: Int = mosaicCount
    ) -> [String] {
        members(of: folder, in: recipes)
            .compactMap(\.coverPath)
            .prefix(limit)
            .map { $0 }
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

/// A folder in Kitchen's top strip: a mosaic of member covers with the
/// recipe count over it, the name beneath, and a drop target for filing a recipe by dragging it here.
struct FolderTile: View {
    let folder: Folder
    let recipes: [Recipe]
    let coverRefreshID: (UUID) -> UUID
    let onDrop: ([Recipe]) -> Void

    @State private var isTargeted = false

    private let side: CGFloat = 108

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            mosaic
                .frame(width: side, height: side)
                .overlay { countBadge }
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
                .overlay {
                    RoundedRectangle(cornerRadius: UniRadius.md)
                        .strokeBorder(
                            isTargeted ? UniColor.terracotta : UniColor.hairline,
                            lineWidth: isTargeted ? 2 : 1
                        )
                }
                .scaleEffect(isTargeted ? 1.04 : 1)
                .animation(UniMotion.standard, value: isTargeted)

            Text(folder.name)
                .uniText(UniFont.label)
                .lineLimit(1)
        }
        .frame(width: side, alignment: .leading)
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
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(UniColor.white)
            .padding(UniSpace.s2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .accessibilityHidden(true)
    }

    private var mosaic: some View {
        let paths = FolderPreview.coverPaths(of: folder, in: recipes)

        return Grid(horizontalSpacing: 1, verticalSpacing: 1) {
            GridRow {
                cell(paths, 0)
                cell(paths, 1)
            }
            GridRow {
                cell(paths, 2)
                cell(paths, 3)
            }
        }
        .background(UniColor.surfaceWarm)
    }

    @ViewBuilder
    private func cell(_ paths: [String], _ index: Int) -> some View {
        if index < paths.count {
            RecipeCoverImage(path: paths[index], refreshID: refreshID(for: paths[index]))
        } else {
            UniColor.surfaceWarm2
        }
    }

    private func refreshID(for path: String) -> UUID {
        guard let recipe = recipes.first(where: { $0.coverPath == path }) else {
            return UUID()
        }
        return coverRefreshID(recipe.id)
    }
}

/// The tile at the end of the strip that makes a new folder.
struct NewFolderTile: View {
    let action: () -> Void

    private let side: CGFloat = 108

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: UniSpace.s2) {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .fill(UniColor.surfaceWarm)
                    .frame(width: side, height: side)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(UniColor.terracotta)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: UniRadius.md)
                            .strokeBorder(UniColor.hairline, lineWidth: 1)
                    }

                Text("New folder")
                    .uniText(UniFont.label)
                    .lineLimit(1)
            }
            .frame(width: side, alignment: .leading)
        }
        .buttonStyle(.uniPressable)
    }
}
