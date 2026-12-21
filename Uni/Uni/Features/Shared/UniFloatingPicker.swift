import SwiftUI

/// Sizes shared by the navigation dock and the action dock.
enum UniDockMetrics {
    static let iconSize: CGFloat = 21
    static let itemHeight: CGFloat = 34
    static let inset = UniSpace.s1
    static let navigationWidth: CGFloat = 216
    static let navigationVerticalInset: CGFloat = 9
    /// How much the selection bubble swells while a finger scrubs the dock.
    static let scrubScale: CGFloat = 1.1
}

/// The navigation dock's picker: solid icons on frosted glass, a bubble
/// behind the selected one, and a finger can scrub across it.
struct UniFloatingPicker<Item: Identifiable & Hashable>: View {
    @Binding private var selection: Item
    @State private var width: CGFloat = 0
    @State private var scrubX: CGFloat?

    private let items: [Item]
    private let systemImage: (Item) -> String
    private let title: (Item) -> String
    private let photo: (Item) -> URL?
    private let verticalInset: CGFloat
    /// False when the picker sits inside a dock that draws the glass.
    private let drawsGlass: Bool

    init(
        selection: Binding<Item>,
        items: [Item],
        systemImage: @escaping (Item) -> String,
        title: @escaping (Item) -> String,
        photo: @escaping (Item) -> URL? = { _ in nil },
        drawsGlass: Bool = true,
        verticalInset: CGFloat = UniDockMetrics.inset
    ) {
        self.drawsGlass = drawsGlass
        _selection = selection
        self.items = items
        self.systemImage = systemImage
        self.title = title
        self.photo = photo
        self.verticalInset = verticalInset
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                pickerItem(item)
            }
        }
        .padding(.horizontal, UniDockMetrics.inset)
        .padding(.vertical, verticalInset)
        .background(alignment: .leading) { bubble }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Capsule())
        .gesture(scrubGesture)
        .modifier(DockGlassIfNeeded(isOn: drawsGlass))
    }

    private var itemWidth: CGFloat {
        guard !items.isEmpty else { return 0 }
        return max(0, width - UniDockMetrics.inset * 2) / CGFloat(items.count)
    }

    private var target: Item {
        guard let scrubX, itemWidth > 0 else { return selection }
        let index = Int((scrubX - UniDockMetrics.inset) / itemWidth)
        return items[min(items.count - 1, max(0, index))]
    }

    private var bubble: some View {
        UniSelectionBubble()
            .frame(width: itemWidth, height: UniDockMetrics.itemHeight)
            .scaleEffect(scrubX == nil ? 1 : UniDockMetrics.scrubScale)
            .offset(x: bubbleX)
            .allowsHitTesting(false)
    }

    private var bubbleX: CGFloat {
        let inset = UniDockMetrics.inset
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
        accessible(
            glyph(for: item)
                .frame(maxWidth: .infinity)
                .frame(height: UniDockMetrics.itemHeight),
            item: item
        )
    }

    /// An item's photo when it has one, such as the cook's profile picture,
    /// in a white ring that turns terracotta while selected; otherwise its
    /// symbol.
    @ViewBuilder
    private func glyph(for item: Item) -> some View {
        let symbol = Image(systemName: systemImage(item))
            .font(.system(size: UniDockMetrics.iconSize, weight: .regular))
            .symbolVariant(.fill)
            .foregroundStyle(UniColor.dockIconSolid)

        if let url = photo(item) {
            let side = UniDockMetrics.iconSize + 5
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                symbol
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .overlay {
                Circle().strokeBorder(
                    item == target ? UniColor.active : UniColor.white,
                    lineWidth: 2
                )
            }
        } else {
            symbol
        }
    }

    private func accessible(_ view: some View, item: Item) -> some View {
        view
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

/// The dock's glass, unless something around the picker already draws it.
private struct DockGlassIfNeeded: ViewModifier {
    let isOn: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn {
            content.uniDockGlass(in: Capsule())
        } else {
            content
        }
    }
}
