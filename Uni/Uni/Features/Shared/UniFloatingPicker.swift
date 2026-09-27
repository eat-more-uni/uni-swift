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
        case .dock: 34
        case .compact: 26
        }
    }

    fileprivate var iconSize: CGFloat {
        switch self {
        case .dock: 21
        case .compact: 13
        }
    }

    fileprivate var inset: CGFloat {
        switch self {
        case .dock: UniSpace.s1
        case .compact: 2
        }
    }

    fileprivate var scrubScale: CGFloat {
        switch self {
        case .dock: 1.1
        case .compact: 1.04
        }
    }

    /// The dock floats on glass and can be scrubbed; compact pickers sit
    /// flat on the page and switch on tap.
    fileprivate var floats: Bool { self == .dock }
}

/// Icon-only selection chrome shared by the navigation dock and compact
/// in-screen view pickers. A translucent pill and a filled icon mark the
/// selection.
struct UniFloatingPicker<Item: Identifiable & Hashable>: View {
    @Binding private var selection: Item
    @State private var width: CGFloat = 0
    @State private var scrubX: CGFloat?

    private let items: [Item]
    private let appearance: UniFloatingPickerAppearance
    private let systemImage: (Item) -> String
    private let title: (Item) -> String
    private let photo: (Item) -> URL?

    init(
        selection: Binding<Item>,
        items: [Item],
        appearance: UniFloatingPickerAppearance = .dock,
        systemImage: @escaping (Item) -> String,
        title: @escaping (Item) -> String,
        photo: @escaping (Item) -> URL? = { _ in nil }
    ) {
        _selection = selection
        self.items = items
        self.appearance = appearance
        self.systemImage = systemImage
        self.title = title
        self.photo = photo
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
        .modifier(FloatingChrome(isEnabled: appearance.floats, scrub: scrubGesture))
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
        UniSelectionBubble()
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

    @ViewBuilder
    private func pickerItem(_ item: Item) -> some View {
        let icon = glyph(for: item)
            .frame(width: appearance.itemWidth)
            .frame(maxWidth: appearance.itemWidth == nil ? .infinity : nil)
            .frame(height: appearance.itemHeight)

        if appearance.floats {
            accessible(icon, item: item)
        } else {
            accessible(
                icon.contentShape(Capsule()).onTapGesture {
                    withAnimation(UniMotion.liquid) { selection = item }
                },
                item: item
            )
        }
    }

    /// An item's photo when it has one, such as the cook's profile picture,
    /// in a white ring that turns terracotta while selected; otherwise its
    /// symbol.
    @ViewBuilder
    private func glyph(for item: Item) -> some View {
        let symbol = Image(systemName: systemImage(item))
            .font(.system(size: appearance.iconSize, weight: .regular))
            .symbolVariant(appearance.floats || item == target ? .fill : .none)
            .foregroundStyle(iconColor(for: item))

        if let url = photo(item) {
            let side = appearance.iconSize + 5
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                symbol
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .overlay {
                Circle().strokeBorder(
                    item == target ? UniColor.terracotta : UniColor.white,
                    lineWidth: 2
                )
            }
        } else {
            symbol
        }
    }

    /// The dock's icons are all solid; its bubble marks the selection.
    private func iconColor(for item: Item) -> Color {
        if appearance.floats { return UniColor.dockIconSolid }
        return item == target ? UniColor.terracottaBright : UniColor.dockIcon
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

/// Glass and scrubbing for the floating dock; nothing for flat pickers.
private struct FloatingChrome<Scrub: Gesture>: ViewModifier {
    let isEnabled: Bool
    let scrub: Scrub

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .contentShape(Capsule())
                .gesture(scrub)
                .uniDockGlass(in: Capsule())
        } else {
            content
        }
    }
}
