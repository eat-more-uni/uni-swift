import Supabase
import SwiftUI
import UIKit

struct RecipeCoverImage: View {
    let path: String?
    let refreshID: UUID
    let contentMode: ContentMode
    let placeholderTitle: String?
    let placeholderAspectRatio: CGFloat
    private let request: CoverImageRequest?

    @State private var loadedCover: LoadedCover?

    struct LoadedCover {
        let request: CoverImageRequest
        let image: UIImage

        func image(for currentRequest: CoverImageRequest?) -> UIImage? {
            currentRequest == request ? image : nil
        }
    }

    // SwiftUI retains State when a mosaic cell changes recipes. Never show
    // that cell's old image for the new request, even before its task starts.
    private var loadedImage: UIImage? {
        guard let request else { return nil }
        return loadedCover?.image(for: request) ?? CoverImageCache.shared.image(for: request)
    }

    init(
        path: String?,
        refreshID: UUID,
        contentMode: ContentMode = .fill,
        placeholderTitle: String? = nil,
        placeholderAspectRatio: CGFloat = 4 / 3
    ) {
        self.path = path
        self.refreshID = refreshID
        self.contentMode = contentMode
        self.placeholderTitle = placeholderTitle
        self.placeholderAspectRatio = placeholderAspectRatio
        let request = path.map { CoverImageRequest(path: $0, refreshID: refreshID) }
        self.request = request
        _loadedCover = State(initialValue: request.flatMap { request in
            CoverImageCache.shared.image(for: request).map { LoadedCover(request: request, image: $0) }
        })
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
                loadedCover = nil
                return
            }
            let image = await CoverImageCache.shared.load(request)
            if !Task.isCancelled {
                loadedCover = image.map { LoadedCover(request: request, image: $0) }
            }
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
                .aspectRatio(placeholderAspectRatio, contentMode: .fit)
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
            let layout = PlaceholderCoverTitleLayout(
                title: title,
                width: geometry.size.width,
                height: geometry.size.height
            )

            VStack(alignment: .leading, spacing: geometry.size.width * 0.025) {
                ForEach(Array(layout.lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text)
                        .font(.system(size: line.fontSize, weight: .semibold))
                        .foregroundStyle(UniColor.ink1.opacity(0.82))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(geometry.size.width * 0.1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}

struct PlaceholderCoverTitleLayout {
    struct Line {
        let text: String
        let fontSize: CGFloat
    }

    let lines: [Line]

    init(title: String, width: CGFloat, height: CGFloat? = nil) {
        let words = title.split(whereSeparator: \Character.isWhitespace).map(String.init)
        let availableWidth = width * 0.8
        let availableHeight = (height ?? width) * 0.8
        // GeometryReader can report a zero or non-finite size mid-transition;
        // there is no room for a title then, and fitting would not terminate.
        guard !words.isEmpty,
              availableWidth.isFinite, availableWidth > 0,
              availableHeight.isFinite, availableHeight > 0 else {
            lines = []
            return
        }

        let spacing = width * 0.025
        var bestLines: [Line] = []
        var bestHeight = CGFloat.zero

        for count in 1...words.count {
            let candidate = Self.fittedLines(
                Self.balancedLines(words: words, count: count),
                availableWidth: availableWidth
            )
            let candidateHeight = Self.totalHeight(candidate, spacing: spacing)
            if candidateHeight <= availableHeight, candidateHeight > bestHeight {
                bestLines = candidate
                bestHeight = candidateHeight
            }
        }

        if bestLines.isEmpty {
            let singleLine = Self.fittedLines(
                [words.joined(separator: " ")],
                availableWidth: availableWidth
            )
            let scale = availableHeight / Self.totalHeight(singleLine, spacing: spacing)
            lines = singleLine.map { Line(text: $0.text, fontSize: $0.fontSize * scale) }
        } else {
            lines = bestLines
        }
    }

    private static func balancedLines(words: [String], count: Int) -> [String] {
        var result: [String] = []
        var start = 0

        for lineIndex in 0..<count {
            let remainingLines = count - lineIndex
            if remainingLines == 1 {
                result.append(words[start...].joined(separator: " "))
                break
            }

            let maximumEnd = words.count - remainingLines + 1
            let remainingText = words[start...].joined(separator: " ")
            let targetWidth = measuredWidth(of: remainingText) / CGFloat(remainingLines)
            var bestEnd = start + 1
            var bestDifference = CGFloat.greatestFiniteMagnitude

            for end in (start + 1)...maximumEnd {
                let text = words[start..<end].joined(separator: " ")
                let difference = abs(measuredWidth(of: text) - targetWidth)
                if difference < bestDifference {
                    bestDifference = difference
                    bestEnd = end
                }
            }

            result.append(words[start..<bestEnd].joined(separator: " "))
            start = bestEnd
        }

        return result
    }

    private static func fittedLines(
        _ textLines: [String],
        availableWidth: CGFloat
    ) -> [Line] {
        textLines.map { text in
            Line(
                text: text,
                fontSize: fittedFontSize(for: text, width: availableWidth)
            )
        }
    }

    /// Text width grows almost linearly with font size, so scaling a
    /// measurement converges in a few steps instead of a binary search's 20.
    /// It stops just short of `width`, never past it, within the bound below.
    /// This runs on the main thread during layout, so the final shrink is
    /// bounded: an unbounded loop here froze the app until the watchdog
    /// killed it.
    private static func fittedFontSize(for text: String, width: CGFloat) -> CGFloat {
        guard width.isFinite, width > 0 else { return 0 }
        var fontSize: CGFloat = 100
        for _ in 0..<4 {
            let measured = measuredWidth(of: text, fontSize: fontSize)
            guard measured > 0 else { return 0 }
            fontSize *= width / measured
        }
        for _ in 0..<64 where measuredWidth(of: text, fontSize: fontSize) > width {
            fontSize *= 0.995
        }
        return fontSize
    }

    private static func totalHeight(_ lines: [Line], spacing: CGFloat) -> CGFloat {
        let textHeight = lines.reduce(CGFloat.zero) { result, line in
            result + UIFont.systemFont(ofSize: line.fontSize, weight: .semibold).lineHeight
        }
        return textHeight + spacing * CGFloat(max(0, lines.count - 1))
    }

    private static func measuredWidth(of text: String) -> CGFloat {
        measuredWidth(of: text, fontSize: 100)
    }

    private static func measuredWidth(of text: String, fontSize: CGFloat) -> CGFloat {
        let font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        return (text as NSString).size(withAttributes: [.font: font]).width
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
    private var pending: [CoverImageRequest: Task<UIImage?, Never>] = [:]
    private var offlineCache: OfflineRecipeCache?

    func configure(cache: OfflineRecipeCache) {
        clear()
        offlineCache = cache
    }

    func clear() {
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
        images.removeAllObjects()
    }

    func image(for request: CoverImageRequest) -> UIImage? {
        images.object(forKey: key(for: request))
    }

    func insert(_ image: UIImage, for request: CoverImageRequest) {
        images.setObject(image, forKey: key(for: request))
    }

    func load(_ request: CoverImageRequest) async -> UIImage? {
        if let image = image(for: request) { return image }
        if let pending = pending[request] { return await pending.value }

        let cache = offlineCache
        let task = Task<UIImage?, Never> {
            if let data = await cache?.coverData(path: request.path),
               let image = UIImage(data: data) {
                return image
            }
            guard !Task.isCancelled,
                  let signedURL = try? await supabase.storage
                    .from("recipe-covers")
                    .createSignedURL(
                        path: request.path,
                        expiresIn: 3_600,
                        cacheNonce: request.refreshID.uuidString
                    ),
                  let (data, _) = try? await URLSession.shared.data(from: signedURL),
                  let image = UIImage(data: data) else { return nil }
            await cache?.saveCover(data, path: request.path)
            return image
        }
        pending[request] = task
        let image = await task.value
        pending[request] = nil
        if let image { insert(image, for: request) }
        return image
    }

    private func key(for request: CoverImageRequest) -> NSString {
        "\(request.path)|\(request.refreshID.uuidString)" as NSString
    }
}
