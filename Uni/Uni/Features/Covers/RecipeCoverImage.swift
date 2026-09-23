import Supabase
import SwiftUI
import UIKit

struct RecipeCoverImage: View {
    let path: String?
    let refreshID: UUID
    let contentMode: ContentMode
    let placeholderTitle: String?
    private let request: CoverImageRequest?

    @State private var loadedImage: UIImage?

    init(
        path: String?,
        refreshID: UUID,
        contentMode: ContentMode = .fill,
        placeholderTitle: String? = nil
    ) {
        self.path = path
        self.refreshID = refreshID
        self.contentMode = contentMode
        self.placeholderTitle = placeholderTitle
        let request = path.map { CoverImageRequest(path: $0, refreshID: refreshID) }
        self.request = request
        _loadedImage = State(initialValue: request.flatMap(CoverImageCache.shared.image(for:)))
    }

    var body: some View {
        Group {
            if let loadedImage {
                cover(Image(uiImage: loadedImage))
            } else if path != nil {
                placeholder
                    .overlay {
                        ProgressView()
                    }
            } else {
                placeholder
            }
        }
        .clipped()
        .task(id: request) {
            guard let request else {
                loadedImage = nil
                return
            }
            if let cached = CoverImageCache.shared.image(for: request) {
                loadedImage = cached
                return
            }

            loadedImage = nil
            guard let signedURL = try? await supabase.storage
                .from("recipe-covers")
                .createSignedURL(
                    path: request.path,
                    expiresIn: 3_600,
                    cacheNonce: request.refreshID.uuidString
                ),
                let (data, _) = try? await URLSession.shared.data(from: signedURL),
                let image = UIImage(data: data) else { return }

            CoverImageCache.shared.insert(image, for: request)
            loadedImage = image
        }
        .accessibilityLabel(path == nil ? "Cover image placeholder" : "Recipe cover image")
    }

    @ViewBuilder
    private var placeholder: some View {
        let image = ZStack {
            UniColor.surfaceWarm2
            UniColor.terracottaWash.opacity(0.72)

            if let placeholderTitle,
               !placeholderTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                PlaceholderCoverTitle(title: placeholderTitle)
            }
        }

        switch contentMode {
        case .fit:
            image
                .aspectRatio(4 / 3, contentMode: .fit)
                .frame(maxWidth: .infinity)
        case .fill:
            image
        }
    }

    @ViewBuilder
    private func cover(_ image: Image) -> some View {
        switch contentMode {
        case .fit:
            image.resizable().scaledToFit()
        case .fill:
            image.resizable().scaledToFill()
        }
    }
}

private struct PlaceholderCoverTitle: View {
    let title: String

    var body: some View {
        GeometryReader { geometry in
            let layout = PlaceholderCoverTitleLayout(title: title, width: geometry.size.width)

            VStack(alignment: .leading, spacing: geometry.size.width * 0.025) {
                ForEach(Array(layout.lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text)
                        .font(.system(size: line.fontSize, weight: .semibold))
                        .foregroundStyle(UniColor.ink1.opacity(0.82))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(geometry.size.width * 0.1)
        }
    }
}

struct PlaceholderCoverTitleLayout {
    struct Line {
        let text: String
        let fontSize: CGFloat
    }

    let lines: [Line]

    init(title: String, width: CGFloat) {
        let words = title.split(whereSeparator: \Character.isWhitespace).map(String.init)
        guard !words.isEmpty else {
            lines = []
            return
        }

        let limit = 14
        let visibleWords = Array(words.prefix(limit))
        var textLines = Self.lines(for: visibleWords)
        if words.count > limit, let last = textLines.indices.last {
            textLines[last] += "…"
        }

        lines = textLines.enumerated().map { index, text in
            Line(
                text: text,
                fontSize: Self.fontSize(
                    for: text,
                    width: width,
                    isLead: index == 0 && textLines.count > 1
                )
            )
        }
    }

    private static func lines(for words: [String]) -> [String] {
        if words.count <= 3 {
            return [words.joined(separator: " ")]
        }
        if words.count == 4 {
            return [
                words[..<2].joined(separator: " "),
                words[2...].joined(separator: " ")
            ]
        }

        let firstBreak = words.prefix(2).joined(separator: " ").count < 9 ? 3 : 2
        let remainder = Array(words[firstBreak...])
        var bestBreak = 1
        var bestDifference = Int.max

        for index in 1..<remainder.count {
            let firstLength = remainder[..<index].joined(separator: " ").count
            let secondLength = remainder[index...].joined(separator: " ").count
            let difference = abs(firstLength - secondLength)
            if difference < bestDifference {
                bestDifference = difference
                bestBreak = index
            }
        }

        return [
            words[..<firstBreak].joined(separator: " "),
            remainder[..<bestBreak].joined(separator: " "),
            remainder[bestBreak...].joined(separator: " ")
        ]
    }

    private static func fontSize(
        for line: String,
        width: CGFloat,
        isLead: Bool
    ) -> CGFloat {
        let availableWidth = width * 0.8
        let measuringFont = UIFont.systemFont(ofSize: 100, weight: .semibold)
        let measuredWidth = (line as NSString).size(withAttributes: [.font: measuringFont]).width
        let fittedSize = measuredWidth > 0 ? 100 * availableWidth / measuredWidth : 0
        if isLead {
            return min(width * 0.26, max(width * 0.19, fittedSize))
        }
        return min(width * 0.18, max(width * 0.08, fittedSize))
    }
}

struct CoverImageRequest: Hashable {
    let path: String
    let refreshID: UUID
}

@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()

    private let images = NSCache<NSString, UIImage>()

    func image(for request: CoverImageRequest) -> UIImage? {
        images.object(forKey: key(for: request))
    }

    func insert(_ image: UIImage, for request: CoverImageRequest) {
        images.setObject(image, forKey: key(for: request))
    }

    private func key(for request: CoverImageRequest) -> NSString {
        "\(request.path)|\(request.refreshID.uuidString)" as NSString
    }
}
