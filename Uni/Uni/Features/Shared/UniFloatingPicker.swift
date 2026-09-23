import SwiftUI

/// Icon-only selection chrome shared by the navigation dock and compact
/// in-screen view pickers. Tap or scrub to move the selection bubble.
struct UniFloatingPicker<Item: Identifiable & Hashable>: View {
    @Binding private var selection: Item
    @State private var width: CGFloat = 0
    @State private var scrubX: CGFloat?

    private let items: [Item]
    private let fixedItemWidth: CGFloat?
    private let itemHeight: CGFloat
    private let iconSize: CGFloat
    private let inset: CGFloat
    private let systemImage: (Item) -> String
    private let title: (Item) -> String

    init(
        selection: Binding<Item>,
        items: [Item],
        itemWidth: CGFloat? = nil,
        itemHeight: CGFloat = 40,
        iconSize: CGFloat = 19,
        inset: CGFloat = UniSpace.s1,
        systemImage: @escaping (Item) -> String,
        title: @escaping (Item) -> String
    ) {
        _selection = selection
        self.items = items
        fixedItemWidth = itemWidth
        self.itemHeight = itemHeight
        self.iconSize = iconSize
        self.inset = inset
        self.systemImage = systemImage
        self.title = title
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                pickerItem(item)
            }
        }
        .padding(inset)
        .background(alignment: .leading) { bubble }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Capsule())
        .gesture(scrubGesture)
        .uniFloatingGlass(in: Capsule())
        .sensoryFeedback(.selection, trigger: target)
    }

    private var itemWidth: CGFloat {
        guard !items.isEmpty else { return 0 }
        return max(0, width - inset * 2) / CGFloat(items.count)
    }

    private var target: Item {
        guard let scrubX, itemWidth > 0 else { return selection }
        let index = Int((scrubX - inset) / itemWidth)
        return items[min(items.count - 1, max(0, index))]
    }

    private var bubble: some View {
        UniSelectionBubble()
            .frame(width: itemWidth, height: itemHeight)
            .scaleEffect(scrubX == nil ? 1 : 1.1)
            .offset(x: bubbleX)
            .allowsHitTesting(false)
    }

    private var bubbleX: CGFloat {
        guard itemWidth > 0 else { return inset }
        if let scrubX {
            return min(
                max(inset, scrubX - itemWidth / 2),
                inset + itemWidth * CGFloat(items.count - 1)
            )
        }
        let index = items.firstIndex(of: selection) ?? 0
        return inset + itemWidth * CGFloat(index)
    }

    private var scrubGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                withAnimation(UniMotion.liquid) { scrubX = value.location.x }
            }
            .onEnded { _ in
                let landed = target
                withAnimation(UniMotion.liquid) {
                    selection = landed
                    scrubX = nil
                }
            }
    }

    private func pickerItem(_ item: Item) -> some View {
        Image(systemName: systemImage(item))
            .font(.system(size: iconSize, weight: .regular))
            .foregroundStyle(item == target ? UniColor.terracottaBright : UniColor.dockIcon)
            .frame(width: fixedItemWidth)
            .frame(maxWidth: fixedItemWidth == nil ? .infinity : nil)
            .frame(height: itemHeight)
            .accessibilityElement()
            .accessibilityLabel(title(item))
            .accessibilityAddTraits(
                item == selection ? [.isButton, .isSelected] : .isButton
            )
            .accessibilityAction {
                withAnimation(UniMotion.liquid) { selection = item }
            }
    }
}
