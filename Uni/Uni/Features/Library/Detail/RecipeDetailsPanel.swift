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
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: UniSpace.s2) {
                            ForEach(folders) { folder in
                                Label(folder.name, systemImage: folder.permanentKind == .saved ? "bookmark" : "folder")
                                    .uniText(UniFont.label)
                                    .padding(.horizontal, UniSpace.s3)
                                    .padding(.vertical, 6)
                                    .background(UniColor.surfaceWarm2, in: Capsule())
                            }
                        }
                    }
                    .scrollClipDisabled()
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

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: UniSpace.s1) {
            configuration.title
            configuration.icon
                .imageScale(.small)
        }
    }
}
