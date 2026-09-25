import SwiftUI

enum UniFloatingPickerAppearance {
    case dock
    case compact

    fileprivate var itemWidth: CGFloat? {
        switch self {
        case .dock: nil
        case .compact: 26
        }
    }

    fileprivate var itemHeight: CGFloat {
        switch self {
        case .dock: 40
        case .compact: 24
        }
    }

    fileprivate var iconSize: CGFloat {
        switch self {
        case .dock: 19
        case .compact: 13
        }
    }

    fileprivate var inset: CGFloat {
        switch self {
        case .dock: UniSpace.s1
        case .compact: UniSpace.s1
        }
    }

    fileprivate var scrubScale: CGFloat {
        switch self {
        case .dock: 1.1
        case .compact: 1.04
        }
    }

    fileprivate var glassProminence: UniGlassProminence {
        switch self {
        case .dock: .standard
        case .compact: .subtle
        }
    }
}

/// Icon-only selection chrome shared by the navigation dock and compact
/// in-screen view pickers. Tap or scrub to move the selection bubble.
struct UniFloatingPicker<Item: Identifiable & Hashable>: View {
    @Binding private var selection: Item
    @State private var width: CGFloat = 0
    @State private var scrubX: CGFloat?

    private let items: [Item]
    private let appearance: UniFloatingPickerAppearance
    private let systemImage: (Item) -> String
    private let title: (Item) -> String

    init(
        selection: Binding<Item>,
        items: [Item],
        appearance: UniFloatingPickerAppearance = .dock,
        systemImage: @escaping (Item) -> String,
        title: @escaping (Item) -> String
    ) {
        _selection = selection
        self.items = items
        self.appearance = appearance
        self.systemImage = systemImage
        self.title = title
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                pickerItem(item)
            }
        }
        .padding(appearance.inset)
        .background(alignment: .leading) { bubble }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Capsule())
        .gesture(scrubGesture)
        .uniFloatingGlass(in: Capsule(), prominence: appearance.glassProminence)
        .sensoryFeedback(.selection, trigger: target)
    }

    private var itemWidth: CGFloat {
        guard !items.isEmpty else { return 0 }
        return max(0, width - appearance.inset * 2) / CGFloat(items.count)
    }

    private var target: Item {
        guard let scrubX, itemWidth > 0 else { return selection }
        let index = Int((scrubX - appearance.inset) / itemWidth)
        return items[min(items.count - 1, max(0, index))]
    }

    private var bubble: some View {
        UniSelectionBubble(prominence: appearance.glassProminence)
            .frame(width: itemWidth, height: appearance.itemHeight)
            .scaleEffect(scrubX == nil ? 1 : appearance.scrubScale)
            .offset(x: bubbleX)
            .allowsHitTesting(false)
    }

    private var bubbleX: CGFloat {
        guard itemWidth > 0 else { return appearance.inset }
        if let scrubX {
            return min(
                max(appearance.inset, scrubX - itemWidth / 2),
                appearance.inset + itemWidth * CGFloat(items.count - 1)
            )
        }
        let index = items.firstIndex(of: selection) ?? 0
        return appearance.inset + itemWidth * CGFloat(index)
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
            .font(.system(size: appearance.iconSize, weight: .regular))
            .foregroundStyle(item == target ? UniColor.terracottaBright : UniColor.dockIcon)
            .frame(width: appearance.itemWidth)
            .frame(maxWidth: appearance.itemWidth == nil ? .infinity : nil)
            .frame(height: appearance.itemHeight)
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
