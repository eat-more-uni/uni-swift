import SwiftUI

enum UniIconButtonSize {
    /// In-line pickers, like the gallery and list toggle.
    case compact
    /// Navigation chrome: back, close and overflow.
    case navigation
    /// Primary actions, like the + in a top bar.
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

/// The symbol inside every glassless icon control. Selected toggles show a
/// filled symbol inside a gray outline; everything else shows the outline
/// symbol on its own.
private struct UniIconGlyph: View {
    let systemImage: String
    let size: UniIconButtonSize
    let tint: Color
    let isSelected: Bool

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size.iconSize, weight: .regular))
            .symbolVariant(isSelected ? .fill : .none)
            .foregroundStyle(tint)
            .frame(width: size.side, height: size.side)
            .overlay {
                if isSelected {
                    Circle().strokeBorder(UniColor.hairlineStrong, lineWidth: 1)
                }
            }
            .contentShape(Circle())
    }
}

/// A system-style icon button with no glass behind it. Taps give a light
/// haptic and a slight grow.
struct UniIconButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    private let title: String
    private let systemImage: String
    private let size: UniIconButtonSize
    private let tint: Color
    private let isSelected: Bool?
    private let action: () -> Void

    /// An action button, drawn in `tint`.
    init(
        _ title: String,
        systemImage: String,
        size: UniIconButtonSize = .regular,
        tint: Color = UniColor.terracotta,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.tint = tint
        self.isSelected = nil
        self.action = action
    }

    /// A toggle that is filled and outlined while selected.
    init(
        _ title: String,
        systemImage: String,
        size: UniIconButtonSize = .regular,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.tint = isSelected ? UniColor.terracottaBright : UniColor.dockIcon
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            UniIconGlyph(
                systemImage: systemImage,
                size: size,
                tint: tint,
                isSelected: isSelected == true
            )
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.uniGrow)
        .sensoryFeedback(isSelected == nil ? .impact(weight: .light) : .selection, trigger: taps)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected == true ? .isSelected : [])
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
        tint: Color = UniColor.ink1,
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
            UniIconGlyph(systemImage: systemImage, size: size, tint: tint, isSelected: false)
        }
        .buttonStyle(.uniGrow)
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
        tint: Color = UniColor.terracotta,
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
                .font(.system(size: style == .filled ? 14 : 16, weight: .semibold))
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
        .buttonStyle(.uniGrow)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

/// Pops the current screen, in place of the system back button.
struct UniBackButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        UniIconButton("Back", systemImage: "chevron.left", size: .navigation, tint: UniColor.ink1) {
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
        UniIconButton(title, systemImage: "xmark", size: .navigation, tint: UniColor.ink1, action: action)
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

/// Press feedback for glassless buttons: a slight grow.
struct UniGrowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? UniMotion.growScale : 1)
            .animation(UniMotion.standard, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == UniGrowButtonStyle {
    static var uniGrow: UniGrowButtonStyle { UniGrowButtonStyle() }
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
                .font(.system(size: 15, weight: .semibold))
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
        .buttonStyle(.uniGrow)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}
