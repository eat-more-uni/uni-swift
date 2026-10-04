import SwiftUI

struct TagFlowLayout: Layout {
    var horizontalSpacing: CGFloat = UniSpace.s2
    var verticalSpacing: CGFloat = UniSpace.s2

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        layout(in: proposal.width, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let result = layout(in: bounds.width, subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                anchor: .topLeading,
                proposal: .unspecified
            )
        }
    }

    private func layout(in proposedWidth: CGFloat?, subviews: Subviews) -> Result {
        let availableWidth = proposedWidth ?? .infinity
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var measuredWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > availableWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }

            points.append(CGPoint(x: x, y: y))
            measuredWidth = max(measuredWidth, x + size.width)
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }

        return Result(
            points: points,
            size: CGSize(
                width: proposedWidth ?? measuredWidth,
                height: subviews.isEmpty ? 0 : y + rowHeight
            )
        )
    }

    private struct Result {
        let points: [CGPoint]
        let size: CGSize
    }
}
