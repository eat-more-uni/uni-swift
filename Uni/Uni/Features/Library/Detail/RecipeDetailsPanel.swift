import SwiftUI

/// What a recipe page keeps out of the way: where it came from, its state,
/// when it was added, and its folders. Opened from the caret beside the
/// title.
struct RecipeDetailsPanel: View {
    let recipe: Recipe
    let folders: [Folder]

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s5) {
            if let url = recipe.sourceURL.flatMap(URL.init(string:)) {
                detail("Source") {
                    Link(destination: url) {
                        VStack(alignment: .leading, spacing: UniSpace.s1) {
                            Label(RecipeDetails.sourceTitle(name: recipe.sourceName, url: url), systemImage: "arrow.up.right")
                                .labelStyle(TrailingIconLabelStyle())
                                .uniText(UniFont.title2)
                            Text(url.absoluteString)
                                .uniText(UniFont.meta)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .accessibilityHint("Opens the original recipe")
                }
            }

            detail("Folders") {
                if folders.isEmpty {
                    Text("Not in a folder yet")
                        .uniText(UniFont.body)
                } else {
                    ChipFlow(spacing: UniSpace.s2) {
                        ForEach(folders) { folder in
                            Label(folder.name, systemImage: folder.permanentKind == .saved ? "bookmark" : "folder")
                                .uniText(UniFont.label)
                                .padding(.horizontal, UniSpace.s3)
                                .padding(.vertical, 6)
                                .background(UniColor.surfaceWarm2, in: Capsule())
                        }
                    }
                }
            }

            if !recipe.tags.isEmpty {
                detail("Tags") {
                    ChipFlow(spacing: UniSpace.s2) {
                        ForEach(recipe.tags, id: \.self) { tag in
                            HStack(spacing: UniSpace.s2) {
                                Circle()
                                    .fill(Color.clear)
                                    .frame(width: 5, height: 5)
                                Text(tag)
                            }
                            .uniText(UniFont.label)
                            .padding(.horizontal, UniSpace.s3)
                            .frame(height: 28)
                            .background {
                                TagChipFill()
                                    .fill(UniColor.surfaceWarm2, style: FillStyle(eoFill: true))
                            }
                        }
                    }
                }
            }

            HStack(alignment: .top, spacing: UniSpace.s6) {
                detail("Status") {
                    Text(recipe.status == .draft ? "Draft" : "Published")
                        .uniText(UniFont.body)
                }
                if let added = RecipeDetails.date(from: recipe.createdAt) {
                    detail("Added") {
                        Text(added.formatted(date: .abbreviated, time: .omitted))
                            .uniText(UniFont.body)
                    }
                }
                if let updated = RecipeDetails.date(from: recipe.updatedAt) {
                    detail("Updated") {
                        Text(updated.formatted(date: .abbreviated, time: .omitted))
                            .uniText(UniFont.body)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, UniSpace.s5)
        .padding(.top, UniSpace.s2)
        .padding(.bottom, UniSpace.s6)
    }

    private func detail<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s1) {
            Text(label)
                .uniText(UniFont.meta)
            content()
        }
        .accessibilityElement(children: .contain)
    }
}

enum RecipeDetails {
    /// The line under a recipe's title: the site it came from, or that the
    /// cook wrote it.
    static func sourceLine(for recipe: Recipe) -> String {
        guard let url = recipe.sourceURL.flatMap(URL.init(string:)), url.host() != nil else {
            if let name = recipe.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return name
            }
            return "Your recipe"
        }
        return sourceTitle(name: recipe.sourceName, url: url)
    }

    /// The site's name when the recipe has one, else the link's host.
    static func sourceTitle(name: String?, url: URL) -> String {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return url.host() ?? url.absoluteString
    }

    /// A Postgres timestamp, with or without fractional seconds.
    static func date(from timestamp: String) -> Date? {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return precise.date(from: timestamp) ?? ISO8601DateFormatter().date(from: timestamp)
    }
}

/// Lays chips out in rows, wrapping to the next row when one is full.
private struct ChipFlow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: UniSpace.s1) {
            configuration.title
            configuration.icon
                .imageScale(.small)
        }
    }
}
