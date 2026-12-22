import SwiftUI

enum GalleryLayoutMetrics {
    static let bezel = UniSpace.s2
    static let targetColumnWidth: CGFloat = 180
    static let columnSpacing = UniSpace.s3

    static func contentWidth(for containerWidth: CGFloat) -> CGFloat {
        max(0, containerWidth - bezel * 2)
    }

    static func columnCount(for width: CGFloat) -> Int {
        max(2, Int((width + columnSpacing) / (targetColumnWidth + columnSpacing)))
    }
}

/// Places each item in the shortest column while preserving the item's
/// measured height at the proposed column width.
struct MasonryLayout: Layout {
    var horizontalSpacing: CGFloat = GalleryLayoutMetrics.columnSpacing
    var verticalSpacing: CGFloat = UniSpace.s4
    var fixedColumnCount: Int? = nil

    struct Cache {
        var width: CGFloat = 0
        var frames: [CGRect] = []
        var height: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGSize {
        let width = proposal.width ?? 0
        updateCache(&cache, width: width, subviews: subviews)
        return CGSize(width: width, height: cache.height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) {
        if cache.width != bounds.width || cache.frames.count != subviews.count {
            updateCache(&cache, width: bounds.width, subviews: subviews)
        }

        let placementCount = Self.placementCount(
            frameCount: cache.frames.count,
            subviewCount: subviews.count
        )
        for index in 0..<placementCount {
            let subview = subviews[index]
            let frame = cache.frames[index]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    static func placementCount(frameCount: Int, subviewCount: Int) -> Int {
        min(frameCount, subviewCount)
    }

    private func updateCache(
        _ cache: inout Cache,
        width: CGFloat,
        subviews: Subviews
    ) {
        guard width > 0 else {
            cache = Cache(width: width)
            return
        }

        let columns = fixedColumnCount.map { max(1, $0) } ?? GalleryLayoutMetrics.columnCount(for: width)
        let totalSpacing = horizontalSpacing * CGFloat(columns - 1)
        let columnWidth = max(0, width - totalSpacing) / CGFloat(columns)
        var columnHeights = Array(repeating: CGFloat.zero, count: columns)
        var frames: [CGRect] = []

        for subview in subviews {
            let column = columnHeights.enumerated().min { $0.element < $1.element }?.offset ?? 0
            let size = subview.sizeThatFits(
                ProposedViewSize(width: columnWidth, height: nil)
            )
            let y = columnHeights[column] == 0
                ? 0
                : columnHeights[column] + verticalSpacing
            let x = CGFloat(column) * (columnWidth + horizontalSpacing)
            let frame = CGRect(x: x, y: y, width: columnWidth, height: size.height)

            frames.append(frame)
            columnHeights[column] = frame.maxY
        }

        cache.width = width
        cache.frames = frames
        cache.height = columnHeights.max() ?? 0
    }
}
