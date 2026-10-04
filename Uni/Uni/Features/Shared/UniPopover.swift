import SwiftUI

/// A small card floating over content: a rounded rectangle with a light
/// shadow, and a hairline edge that lifts it off a dark page.
struct UniPopover<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UniRadius.md)
        content
            .padding(.horizontal, UniSpace.s4)
            .padding(.vertical, UniSpace.s3)
            .background(UniColor.popover, in: shape)
            .overlay(shape.strokeBorder(UniColor.hairline, lineWidth: 0.5))
            .uniShadow(.pop)
    }
}

enum UniPopoverMetrics {
    /// Space between the popover and what it points at.
    static let gap = UniSpace.s2
    static let maxWidth: CGFloat = 280
}

extension View {
    /// Shows a `UniPopover` over this view while `item` is set, just above
    /// `anchor`, or below it when there isn't room above. `anchor` is in
    /// this view's coordinates. Tapping anywhere else in the view closes it.
    func uniPopover<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        anchor: @escaping (Item) -> CGRect,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        modifier(UniPopoverModifier(item: item, anchor: anchor, popoverContent: content))
    }
}

private struct UniPopoverModifier<Item: Identifiable, PopoverContent: View>: ViewModifier {
    @Binding var item: Item?
    let anchor: (Item) -> CGRect
    let popoverContent: (Item) -> PopoverContent
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .topLeading) {
                if let item {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { self.item = nil }
                            .accessibilityHidden(true)
                        popover(for: item)
                    }
                }
            }
            .animation(UniMotion.standard, value: item?.id)
    }

    private func popover(for item: Item) -> some View {
        let target = anchor(item)
        return UniPopover { popoverContent(item) }
            .frame(maxWidth: min(UniPopoverMetrics.maxWidth, width))
            .fixedSize(horizontal: false, vertical: true)
            .alignmentGuide(.leading) { size in
                -min(max(0, target.midX - size.width / 2), max(0, width - size.width))
            }
            .alignmentGuide(.top) { size in
                let fitsAbove = target.minY >= size.height + UniPopoverMetrics.gap
                return fitsAbove
                    ? -(target.minY - UniPopoverMetrics.gap - size.height)
                    : -(target.maxY + UniPopoverMetrics.gap)
            }
            .transition(.scale(scale: 0.94).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { self.item = nil }
    }
}
