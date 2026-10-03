import SwiftUI

// Every button in the app is one of the components in this file. They pick
// their own press feedback, from the two styles at the bottom, which are
// private so feature code can't choose the wrong one:
// glassless controls grow, cards, tiles and glass buttons shrink.

enum UniIconButtonSize {
    /// In-line controls.
    case compact
    /// Navigation chrome: back, close and overflow.
    case navigation
    /// A screen's main action, like the + in a top bar.
    case regular

    fileprivate var iconSize: CGFloat {
        switch self {
        case .compact: 13
        case .navigation: 20
        case .regular: 26
        }
    }

    fileprivate var side: CGFloat {
        switch self {
        case .compact: 26
        case .navigation, .regular: 32
        }
    }
}

/// The symbol inside every glassless icon control.
private struct UniIconGlyph: View {
    let systemImage: String
    let size: UniIconButtonSize
    let tint: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size.iconSize, weight: .regular))
            .foregroundStyle(tint)
            .frame(width: size.side, height: size.side)
            .contentShape(Circle())
    }
}

/// A system-style icon button with no glass behind it.
struct UniIconButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    private let title: String
    private let systemImage: String
    private let size: UniIconButtonSize
    private let tint: Color
    private let action: () -> Void

    init(
        _ title: String,
        systemImage: String,
        size: UniIconButtonSize = .regular,
        tint: Color = UniColor.action,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            UniIconGlyph(systemImage: systemImage, size: size, tint: tint)
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(UniGrowStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityLabel(title)
    }
}

/// An icon that opens a menu, drawn like `UniIconButton`.
struct UniIconMenu<Content: View>: View {
    private let title: String
    private let systemImage: String
    private let size: UniIconButtonSize
    private let tint: Color
    private let content: Content

    init(
        _ title: String,
        systemImage: String,
        size: UniIconButtonSize = .navigation,
        tint: Color = UniColor.action,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        Menu {
            content
        } label: {
            UniIconGlyph(systemImage: systemImage, size: size, tint: tint)
        }
        .buttonStyle(UniGrowStyle())
        .accessibilityLabel(title)
    }
}

/// A word-labelled toolbar action for actions that have no natural icon,
/// like Save and Publish. Plain by default; `filled` sits it in a pill.
struct UniTextButton: View {
    enum Style {
        case plain
        case filled
    }

    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    private let title: String
    private let tint: Color
    private let style: Style
    private let widestTitle: String?
    private let action: () -> Void

    init(
        _ title: String,
        tint: Color = UniColor.active,
        style: Style = .plain,
        widestTitle: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.tint = tint
        self.style = style
        self.widestTitle = widestTitle
        self.action = action
    }

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            // Sized to the widest title it can show, so a title that
            // toggles doesn't resize the button.
            ZStack {
                if let widestTitle {
                    Text(widestTitle).hidden()
                }
                Text(title)
            }
                .font(style == .filled ? UniFont.buttonSmall.font : UniFont.buttonPlain.font)
                .foregroundStyle(style == .filled ? UniColor.white : tint)
                .padding(.horizontal, style == .filled ? UniSpace.s3 : UniSpace.s1)
                .frame(minHeight: style == .filled ? 30 : 32)
                .background {
                    if style == .filled {
                        Capsule().fill(tint)
                    }
                }
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Capsule())
                .animation(UniMotion.standard, value: title)
        }
        .buttonStyle(UniGrowStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

/// Pops the current screen, in place of the system back button.
struct UniBackButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        UniIconButton("Back", systemImage: "chevron.left", size: .navigation) {
            dismiss()
        }
    }
}

/// Closes a sheet, in place of a Cancel or Close text button.
struct UniCloseButton: View {
    private let title: String
    private let action: () -> Void

    init(_ title: String = "Close", action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        UniIconButton(title, systemImage: "xmark", size: .navigation, action: action)
    }
}

/// The header row shared by top-level screens: something identifying on the
/// left, actions on the right.
struct UniTopBar<Leading: View, Trailing: View>: View {
    private let leading: Leading
    private let trailing: Trailing

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: UniSpace.s3) {
            leading
            Spacer(minLength: UniSpace.s2)
            trailing
        }
        .frame(height: UniTopBarMetrics.height)
        .padding(.horizontal, UniSpace.s4)
    }
}

enum UniTopBarMetrics {
    static let height: CGFloat = 52
}

/// A toolbar item without the shared glass background iOS 26 draws behind
/// toolbar controls, so glassless buttons stay glassless there.
struct UniToolbarItem<Content: View>: ToolbarContent {
    private let placement: ToolbarItemPlacement
    private let content: Content

    init(placement: ToolbarItemPlacement, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    private var item: some ToolbarContent {
        ToolbarItem(placement: placement) { content }
    }
}

/// A full-width pill for the choices in a confirmation, like Delete or
/// Cancel. `filled` for the choice being confirmed, `plain` for the rest.
struct UniWideButton: View {
    enum Style {
        case filled
        case plain
    }

    @State private var taps = 0

    private let title: String
    private let tint: Color
    private let style: Style
    private let action: () -> Void

    init(_ title: String, tint: Color, style: Style = .filled, action: @escaping () -> Void) {
        self.title = title
        self.tint = tint
        self.style = style
        self.action = action
    }

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Text(title)
                .font(UniFont.button.font)
                .foregroundStyle(style == .filled ? UniColor.white : tint)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background {
                    if style == .filled {
                        Capsule().fill(tint)
                    } else {
                        Capsule().strokeBorder(UniColor.hairlineStrong, lineWidth: 1)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(UniGrowStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

/// A capsule filter tag, filled while selected.
struct UniTagChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(UniFont.tag.font)
                .foregroundStyle(isSelected ? UniColor.ink1 : UniColor.ink2)
                .lineLimit(1)
                .padding(.horizontal, UniSpace.s3)
                .frame(height: 26)
                .background(isSelected ? UniColor.selectionHighlight : .clear, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(
                        isSelected ? UniColor.selectionHighlight : UniColor.hairlineStrong,
                        lineWidth: 1
                    )
                }
        }
        .buttonStyle(UniGrowStyle())
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A choice between a few pages of one thing, as segments in a capsule
/// track. The picked segment sits on a raised bubble that slides to the
/// next. `count` adds a number after a segment's title.
struct UniSegmentedPicker<Option: Hashable>: View {
    @Namespace private var bubble

    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var count: (Option) -> Int? = { _ in nil }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                segment(option)
            }
        }
        .padding(3)
        .background(UniColor.surfaceWarm2, in: Capsule())
    }

    private func segment(_ option: Option) -> some View {
        let isSelected = option == selection
        return Button {
            withAnimation(UniMotion.liquid) { selection = option }
        } label: {
            HStack(spacing: UniSpace.s1) {
                Text(title(option))
                    .font(UniFont.buttonSmall.font)
                    .foregroundStyle(isSelected ? UniColor.ink1 : UniColor.ink3)
                if let count = count(option) {
                    Text("\(count)")
                        .font(UniFont.meta.font.monospacedDigit())
                        .foregroundStyle(UniColor.gray)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background {
                if isSelected {
                    Capsule()
                        .fill(UniColor.canvas)
                        .uniShadow(.card)
                        .matchedGeometryEffect(id: "selection", in: bubble)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(UniGrowStyle())
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A card or tile that does something when tapped.
struct UniTileButton<Label: View>: View {
    @State private var taps = 0

    private let action: () -> Void
    private let label: Label

    init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            label
        }
        .buttonStyle(UniShrinkStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

/// A card or tile that opens another screen.
struct UniTileLink<Destination: View, Label: View>: View {
    private let destination: Destination
    private let label: Label

    init(@ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {
        self.destination = destination()
        self.label = label()
    }

    var body: some View {
        NavigationLink {
            destination
        } label: {
            label
        }
        .buttonStyle(UniShrinkStyle())
    }
}

enum UniFloatingButtonMetrics {
    static let size: CGFloat = 40
    /// Inset from a photo's corner. With `cornerRadius`, concentric with a
    /// photo rounded to `UniRadius.lg`: 8 + 8 = 16.
    static let inset = UniSpace.s2
    static let cornerRadius = UniRadius.sm
}

/// A frosted rounded square for chrome that floats over a photo, like a
/// recipe's back, save and options buttons.
struct UniFloatingButton<Glyph: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    private let title: String
    private let action: () -> Void
    private let glyph: Glyph

    init(_ title: String, action: @escaping () -> Void, @ViewBuilder glyph: () -> Glyph) {
        self.title = title
        self.action = action
        self.glyph = glyph()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UniFloatingButtonMetrics.cornerRadius)
        Button {
            taps += 1
            action()
        } label: {
            glyph
                .foregroundStyle(UniColor.action)
                .frame(width: UniFloatingButtonMetrics.size, height: UniFloatingButtonMetrics.size)
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(UniShrinkStyle())
        .uniGlass(in: shape)
        .uniShadow(.floatSmall)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityLabel(title)
    }
}

extension UniFloatingButton where Glyph == UniFloatingSymbol {
    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.init(title, action: action) { UniFloatingSymbol(systemImage: systemImage) }
    }
}

struct UniFloatingSymbol: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
    }
}

/// Two lines, the lower one shorter: a screen's options.
struct UniOptionsGlyph: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Capsule().frame(width: 18, height: 2.25)
            Capsule().frame(width: 11, height: 2.25)
        }
        .frame(width: 18, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// Glassless controls grow when pressed.
private struct UniGrowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? UniMotion.growScale : 1)
            .animation(UniMotion.standard, value: configuration.isPressed)
    }
}

/// Cards, tiles and floating buttons shrink when pressed.
private struct UniShrinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? UniMotion.pressScale : 1)
            .animation(UniMotion.standard, value: configuration.isPressed)
    }
}
