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

/// A pill whose leading dot is a real hole, so its surrounding surface shows
/// through regardless of where the chip is used.
struct TagChipFill: Shape {
    var holeDiameter: CGFloat = 5
    var leadingInset: CGFloat = UniSpace.s3

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(
            in: rect,
            cornerSize: CGSize(width: rect.height / 2, height: rect.height / 2)
        )
        path.addEllipse(in: CGRect(
            x: rect.minX + leadingInset,
            y: rect.midY - holeDiameter / 2,
            width: holeDiameter,
            height: holeDiameter
        ))
        return path
    }
}
