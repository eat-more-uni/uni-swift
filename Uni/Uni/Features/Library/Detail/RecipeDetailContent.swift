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
    @Binding var methodPage: RecipeMethodPage
    /// The page reports where its cover and title sit; the copy doesn't.
    var reportsLayout = false
    /// Opens the details panel from the caret beside the title.
    var showDetails: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero

            VStack(alignment: .leading, spacing: UniSpace.s6) {
                titleRow
                RecipeMethodSection(recipe: recipe, isLoaded: showsDetails, page: $methodPage)
                if showsDetails {
                    notes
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
        // The cover keeps its full height in any container. The recipe zoom
        // holds a copy of this page to one screen, and a squeezed cover there
        // would jump to full size when the real page takes over.
        .fixedSize(horizontal: false, vertical: true)
        // Large enough that the floating buttons, inset by the bezel, run
        // concentric with it.
        .clipShape(RoundedRectangle(cornerRadius: UniRadius.lg))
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

    /// The title, first thing under the cover, and under it where the
    /// recipe came from, with the caret that opens the rest: the link,
    /// folders and dates.
    private var titleRow: some View {
        VStack(alignment: .leading, spacing: UniSpace.s1) {
            Text(recipe.displayTitle)
                .uniText(UniFont.section)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: UniSpace.s1) {
                Text(RecipeDetails.sourceLine(for: recipe))
                    .uniText(UniFont.label)
                    .foregroundStyle(UniColor.ink3)
                    .lineLimit(1)
                    .onTapGesture(perform: showDetails)
                    .accessibilityHidden(true)
                UniIconButton("Recipe details", systemImage: "chevron.down", size: .compact, tint: UniColor.ink3, action: showDetails)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).maxY } action: { bottom in
            report { $0.cardBottom = bottom + UniSpace.s4 }
        }
    }

    private func report(_ update: (inout CoverZoomDetailLayout) -> Void) {
        guard reportsLayout else { return }
        coverZoom?.updateDetailLayout(for: recipe.id, update)
    }

    @ViewBuilder
    private var notes: some View {
        if let notes = recipe.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
           !notes.isEmpty {
            VStack(alignment: .leading, spacing: UniSpace.s3) {
                Text("Notes")
                    .uniText(UniFont.title2)
                Text(notes)
                    .uniText(UniFont.body)
                    .lineSpacing(4)
                    .padding(UniSpace.s4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
            }
            .padding(.top, UniSpace.s2)
        }
    }
}
