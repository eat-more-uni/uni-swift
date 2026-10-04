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
    /// Shows a `UniPopover` over this view while `item` is set, just under
    /// `anchor`, or above it when there isn't room under, and always fully
    /// on screen. `anchor` is in this view's coordinates. Tapping anywhere
    /// else in the view closes it.
    ///
    /// Put it on a view that doesn't scroll, so a scroll view can't clip it.
    func uniPopover<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        anchor: @escaping (Item) -> CGRect,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        modifier(UniPopoverModifier(item: item, anchor: anchor, popoverContent: content))
    }
}

/// Where a popover of `size` goes for `target` inside `bounds`: under the
/// target, else above it, else as near as fits, and never past the safe
/// edges.
enum UniPopoverPlacement {
    static func origin(for size: CGSize, under target: CGRect, in bounds: CGSize, safe insets: EdgeInsets) -> CGPoint {
        let margin = UniSpace.s3
        let gap = UniPopoverMetrics.gap
        let top = insets.top + margin
        let bottom = bounds.height - insets.bottom - margin
        let x = min(max(margin, target.midX - size.width / 2), max(margin, bounds.width - margin - size.width))
        let below = target.maxY + gap
        let above = target.minY - gap - size.height
        let y: CGFloat = if below + size.height <= bottom {
            below
        } else if above >= top {
            above
        } else {
            min(max(top, below), max(top, bottom - size.height))
        }
        return CGPoint(x: x, y: y)
    }
}

private struct UniPopoverModifier<Item: Identifiable, PopoverContent: View>: ViewModifier {
    @Binding var item: Item?
    let anchor: (Item) -> CGRect
    let popoverContent: (Item) -> PopoverContent
    @State private var bounds: CGSize = .zero
    @State private var insets = EdgeInsets()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { bounds = $0 }
            .onGeometryChange(for: EdgeInsets.self) { proxy in
                // A host drawn under the status bar reports no top inset;
                // the window still has one.
                let window = Self.windowInsets
                return EdgeInsets(
                    top: max(proxy.safeAreaInsets.top, window.top - proxy.frame(in: .global).minY),
                    leading: 0,
                    bottom: max(proxy.safeAreaInsets.bottom, window.bottom),
                    trailing: 0
                )
            } action: { insets = $0 }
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
            .frame(maxWidth: min(UniPopoverMetrics.maxWidth, bounds.width - UniSpace.s3 * 2))
            .fixedSize(horizontal: false, vertical: true)
            .alignmentGuide(.leading) { size in
                -UniPopoverPlacement.origin(for: CGSize(width: size.width, height: size.height), under: target, in: bounds, safe: insets).x
            }
            .alignmentGuide(.top) { size in
                -UniPopoverPlacement.origin(for: CGSize(width: size.width, height: size.height), under: target, in: bounds, safe: insets).y
            }
            .transition(.scale(scale: 0.94, anchor: .top).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { self.item = nil }
    }

    private static var windowInsets: UIEdgeInsets {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets ?? .zero
    }
}
