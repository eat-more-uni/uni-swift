import SwiftUI

/// A recipe's page from the cover down.
///
/// The page scrolls it. While the recipe zooms open or closed, a still copy
/// stands in for the page: a scaled scroll view works its safe area out from
/// where it sits on screen and re-lays itself out, and the content would jump.
struct RecipeDetailContent: View {
    @Environment(CoverZoomCoordinator.self) private var coverZoom: CoverZoomCoordinator?

    /// The page's coordinate space, which cover zoom measures in.
    static let space = "recipeDetail"

    let recipe: Recipe
    let store: RecipeStore
    /// False shows a skeleton in place of the ingredients and instructions.
    let showsDetails: Bool
    /// The page reports where its cover and summary sit; the copy doesn't.
    var reportsLayout = false
    /// The copy lays the folder chips out still, since they sit in a scroll
    /// view too.
    var scrollsFolders = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero

            VStack(alignment: .leading, spacing: UniSpace.s6) {
                summary

                if showsDetails {
                    ingredients
                    instructions
                    notes
                } else {
                    RecipeDetailSkeleton()
                }
            }
            .padding(UniSpace.s4)
        }
        .animation(.smooth(duration: 0.25), value: showsDetails)
    }

    private var hero: some View {
        RecipeCoverImage(
            path: recipe.coverPath,
            refreshID: store.coverRefreshID(for: recipe.id),
            contentMode: .fit,
            placeholderTitle: recipe.displayTitle
        )
        .containerRelativeFrame(.horizontal) { length, _ in
            GalleryLayoutMetrics.contentWidth(for: length)
        }
        .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frame in
            report { layout in
                layout.hero = frame
                layout.restingHeroTop = RecipeDetailMetrics.heroTop
            }
        }
        .padding(.horizontal, GalleryLayoutMetrics.bezel)
        .padding(.top, RecipeDetailMetrics.heroTop)
        .padding(.bottom, UniSpace.s3)
    }

    /// What the gallery already knows, so it shows while the rest loads.
    private var summary: some View {
        VStack(alignment: .leading, spacing: UniSpace.s6) {
            header
            folderChips
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).maxY } action: { bottom in
            report { $0.cardBottom = bottom + UniSpace.s4 }
        }
    }

    private func report(_ update: (inout CoverZoomDetailLayout) -> Void) {
        guard reportsLayout else { return }
        coverZoom?.updateDetailLayout(for: recipe.id, update)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(recipe.status == .draft ? "Draft" : "Published")
                .font(UniFont.tag.font)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(statusColor.opacity(0.15), in: Capsule())
                .foregroundStyle(statusColor)

            Text(recipe.displayTitle)
                .uniText(UniFont.section)

            if let sourceURL = recipe.sourceURL.flatMap(URL.init(string:)) {
                Link(destination: sourceURL) {
                    Label(sourceLabel(for: sourceURL), systemImage: "arrow.up.right.square")
                        .font(UniFont.label.font)
                        .foregroundStyle(UniColor.active)
                }
            }
        }
    }

    private var folderChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Folders")
                .uniText(UniFont.title2)
            if selectedFolders.isEmpty {
                folderChip("Unfiled")
            } else if scrollsFolders {
                ScrollView(.horizontal, showsIndicators: false) {
                    chipRow
                }
            } else {
                chipRow
                    .fixedSize()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
            }
        }
    }

    private var chipRow: some View {
        HStack(spacing: 8) {
            ForEach(selectedFolders) { folder in
                folderChip(folder.name)
            }
        }
    }

    private var ingredients: some View {
        numberedSection("Ingredients", values: recipe.ingredients.map(ingredientText))
    }

    private var instructions: some View {
        numberedSection("Instructions", values: recipe.instructions.map(\.text))
    }

    @ViewBuilder
    private var notes: some View {
        if let notes = recipe.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
           !notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes")
                    .uniText(UniFont.title2)
                Text(notes)
                    .uniText(UniFont.body)
            }
        }
    }

    private func numberedSection(_ title: String, values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .uniText(UniFont.title2)

            if values.isEmpty {
                Text("None")
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.ink3)
            } else {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    HStack(alignment: .firstTextBaseline, spacing: UniSpace.s3) {
                        Text("\(index + 1)")
                            .uniText(UniFont.label)
                            .foregroundStyle(UniColor.gray)
                            .frame(width: 24, alignment: .trailing)
                        Text(value)
                            .uniText(UniFont.body)
                    }
                }
            }
        }
    }

    private var statusColor: Color {
        recipe.status == .draft ? .orange : .green
    }

    private var selectedFolders: [Folder] {
        store.folders.filter { recipe.folderIDs.contains($0.id) }
    }

    private func folderChip(_ name: String) -> some View {
        Label(name, systemImage: "folder")
            .uniText(UniFont.label)
            .padding(.horizontal, UniSpace.s3)
            .padding(.vertical, 6)
            .background(UniColor.surfaceWarm2, in: Capsule())
    }

    private func sourceLabel(for url: URL) -> String {
        recipe.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? url.host()
            ?? "View source"
    }

    private func ingredientText(_ ingredient: Ingredient) -> String {
        [ingredient.quantity, ingredient.unit, ingredient.text]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
            .joined(separator: " ")
    }
}

/// Stand-ins for the ingredients and instructions while they load.
private struct RecipeDetailSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s6) {
            section(rowHeight: 16, trailingInsets: [40, 96, 24, 128])
            section(rowHeight: 44, trailingInsets: [0, 0, 0])
        }
        .phaseAnimator([1, 0.55]) { content, opacity in
            content.opacity(opacity)
        } animation: { _ in
            .easeInOut(duration: 0.9)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading recipe")
    }

    private func section(rowHeight: CGFloat, trailingInsets: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            bar(height: 24)
                .frame(width: 140)
            ForEach(Array(trailingInsets.enumerated()), id: \.offset) { _, inset in
                bar(height: rowHeight)
                    .padding(.trailing, inset)
            }
        }
    }

    private func bar(height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: UniRadius.sm)
            .fill(.quaternary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
