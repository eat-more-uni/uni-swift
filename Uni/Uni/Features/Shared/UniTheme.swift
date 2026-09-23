import SwiftUI
import UIKit

// The Uni design system, transcribed from the design system's
// `colors_and_type.css`. Screens read from these tokens rather than naming
// colours, sizes or durations directly.

enum UniColor {
    // The design system is specified for light only. The dark values below
    // are this app's reading of it: the same warm hues, inverted in
    // lightness, so ink stays warm rather than turning blue-grey.
    static let white = Color(hex: 0xFFFFFF)
    /// The page behind everything.
    static let canvas = Color(light: Color(hex: 0xFFFFFF), dark: Color(hex: 0x121110))
    static let surfaceWarm = Color(light: Color(hex: 0xFAF9F6), dark: Color(hex: 0x1C1A17))
    static let surfaceWarm2 = Color(light: Color(hex: 0xF4F2EC), dark: Color(hex: 0x262320))

    static let ink1 = Color(light: Color(hex: 0x1C1A17), dark: Color(hex: 0xF7F5F1))
    static let ink2 = Color(light: Color(hex: 0x3D3A35), dark: Color(hex: 0xE2DED7))
    static let ink3 = Color(light: Color(hex: 0x6B6A63), dark: Color(hex: 0xB3AFA6))
    static let gray = Color(light: Color(hex: 0x888780), dark: Color(hex: 0x918D85))
    static let hairline = Color(light: Color(hex: 0xECEBE6), dark: Color(hex: 0x2E2B27))
    static let hairlineStrong = Color(light: Color(hex: 0xDEDCD5), dark: Color(hex: 0x3A3733))

    static let terracotta = Color(hex: 0xD96B3C)
    static let terracottaBright = Color(hex: 0xF4742A)
    static let terracottaLight = Color(hex: 0xE8A06B)
    /// Terracotta text, at AA against the surface behind it.
    static let terracottaInk = Color(light: Color(hex: 0xB4521F), dark: Color(hex: 0xE8A06B))
    static let terracottaWash = Color(
        light: Color(hex: 0xFBEFE7),
        dark: Color(hex: 0xD96B3C).opacity(0.18)
    )

    static let teal = Color(hex: 0x0F6E56)
    static let tealInk = Color(light: Color(hex: 0x0C5A47), dark: Color(hex: 0x5FBFA3))
    static let tealWash = Color(
        light: Color(hex: 0xE6F1ED),
        dark: Color(hex: 0x0F6E56).opacity(0.22)
    )

    /// Floating chrome only — the dock and floating circles. Never on cards,
    /// sheets or page backgrounds. These adapt: warm frosted glass in light,
    /// darker and more translucent in dark, so chrome stays legible over
    /// whatever scrolls beneath it.
    static let floatGlass = Color(
        light: Color.white.opacity(0.68),
        dark: Color.black.opacity(0.35)
    )
    static let floatGlassEdge = Color(
        light: Color.white.opacity(0.70),
        dark: Color.white.opacity(0.14)
    )
    /// Tints the dock's glass so the brighter selection bubble reads against it.
    static let floatTint = Color(
        light: surfaceWarm2.opacity(0.7),
        dark: Color.black.opacity(0.35)
    )
    /// Unselected dock icons.
    static let dockIcon = Color(light: ink3, dark: Color.white.opacity(0.72))
}

/// The three sanctioned gradients. There is no fourth.
enum UniGradient {
    static let cta = LinearGradient(
        colors: [UniColor.terracotta, UniColor.terracottaLight],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let logo = LinearGradient(
        colors: [UniColor.terracotta, UniColor.terracottaLight],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let scrim = LinearGradient(
        stops: [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0.12), location: 0.28),
            .init(color: .black.opacity(0.55), location: 0.78),
            .init(color: .black.opacity(0.82), location: 1)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

/// The bigger and more photographic the surface, the larger the radius.
enum UniRadius {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let pill: CGFloat = 999
}

/// 4pt base scale. 16pt is the default padding inside a card.
enum UniSpace {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s8: CGFloat = 32
    static let s10: CGFloat = 40
    static let s12: CGFloat = 48
}

/// Motion confirms a touch; it never decorates.
enum UniMotion {
    static let tap: TimeInterval = 0.12
    static let state: TimeInterval = 0.18
    static let sheet: TimeInterval = 0.24
    static let page: TimeInterval = 0.32

    static let standard = Animation.timingCurve(0.2, 0, 0, 1, duration: tap)
    static let entrance = Animation.timingCurve(0.16, 1, 0.3, 1, duration: sheet)
    static let exit = Animation.timingCurve(0.4, 0, 1, 1, duration: tap)
    /// Resets the dock's size when the cook changes destination.
    static let glide = Animation.smooth(duration: page)
    /// Carries the dock's glass bubble between destinations with a slight
    /// liquid settle — the one place outside the pop that may overshoot.
    static let liquid = Animation.spring(duration: page, bounce: 0.18)
    /// Reserved for the like / save / cooked fill. Nothing else overshoots.
    static let pop = Animation.timingCurve(0.34, 1.56, 0.64, 1, duration: state)

    static let pressScale: CGFloat = 0.98
    static let popScale: CGFloat = 1.15
}

/// Hierarchy comes from size, weight and tracking — never from colour.
///
/// The design system specifies Inter. iOS has no Inter unless it is bundled as
/// a ttf, so these map onto the system face at the same metrics. Bundle Inter
/// and repoint `face` to switch the whole app over.
struct UniTextStyle {
    let size: CGFloat
    let weight: Font.Weight
    let tracking: CGFloat
    let color: Color
    let uppercase: Bool

    init(
        size: CGFloat,
        weight: Font.Weight,
        tracking: CGFloat = 0,
        color: Color = UniColor.ink2,
        uppercase: Bool = false
    ) {
        self.size = size
        self.weight = weight
        self.tracking = tracking
        self.color = color
        self.uppercase = uppercase
    }

    var font: Font { .system(size: size, weight: weight) }
}

enum UniFont {
    private static let tight: CGFloat = -0.015
    private static let overlineTracking: CGFloat = 0.08

    static let display1 = UniTextStyle(
        size: 33, weight: .semibold, tracking: 33 * tight, color: UniColor.ink1
    )
    static let display2 = UniTextStyle(
        size: 26, weight: .semibold, tracking: 26 * tight, color: UniColor.ink1
    )
    static let title1 = UniTextStyle(
        size: 21, weight: .semibold, tracking: 21 * tight, color: UniColor.ink1
    )
    static let title2 = UniTextStyle(
        size: 17, weight: .semibold, color: UniColor.ink1
    )
    static let body = UniTextStyle(size: 16, weight: .regular)
    static let bodySmall = UniTextStyle(size: 14, weight: .regular)
    static let label = UniTextStyle(size: 14, weight: .medium)
    static let meta = UniTextStyle(size: 12, weight: .medium, color: UniColor.gray)
    static let overline = UniTextStyle(
        size: 11,
        weight: .semibold,
        tracking: 11 * overlineTracking,
        color: UniColor.gray,
        uppercase: true
    )
}

/// Photography carries depth, so card shadows stay near-invisible. The float
/// tokens are deliberately heavier and belong only to detached chrome.
enum UniShadow {
    case none
    case card
    case pop
    case floatSmall
    case floatMedium
    case floatLarge

    fileprivate var layers: [(color: Color, radius: CGFloat, y: CGFloat)] {
        let ink = Color(hex: 0x1C1A17)
        switch self {
        case .none:
            return []
        case .card:
            return [(ink.opacity(0.04), 1, 1), (ink.opacity(0.03), 0.5, 1)]
        case .pop:
            return [(ink.opacity(0.10), 10, 6), (ink.opacity(0.06), 3, 2)]
        case .floatSmall:
            return [(ink.opacity(0.12), 8, 6), (ink.opacity(0.08), 3, 2)]
        case .floatMedium:
            return [(ink.opacity(0.16), 15, 12), (ink.opacity(0.10), 5, 4)]
        case .floatLarge:
            return [(ink.opacity(0.20), 26, 22), (ink.opacity(0.12), 9, 8)]
        }
    }
}

extension View {
    func uniText(_ style: UniTextStyle) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .foregroundStyle(style.color)
            .textCase(style.uppercase ? .uppercase : nil)
    }

    func uniShadow(_ shadow: UniShadow) -> some View {
        shadow.layers.reduce(AnyView(self)) { view, layer in
            AnyView(view.shadow(color: layer.color, radius: layer.radius, y: layer.y))
        }
    }

    /// Frosted glass for floating chrome only.
    func uniGlass<S: InsettableShape>(in shape: S) -> some View {
        background(.ultraThinMaterial, in: shape)
            .background(UniColor.floatGlass, in: shape)
            .overlay(shape.strokeBorder(UniColor.floatGlassEdge, lineWidth: 1))
    }

    /// Floating chrome: system Liquid Glass on iOS 26, which reacts to touch;
    /// the frosted fallback with a float shadow before that.
    func uniFloatingGlass<S: InsettableShape>(
        in shape: S,
        prominence: UniGlassProminence = .standard
    ) -> some View {
        modifier(UniFloatingGlass(shape: shape, prominence: prominence))
    }
}

enum UniGlassProminence: Equatable {
    case standard
    case subtle
}

/// One glass style for every piece of floating chrome, so the dock and the
/// create button always match.
private struct UniFloatingGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S
    let prominence: UniGlassProminence

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(glass, in: shape)
        } else if prominence == .subtle {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(UniColor.floatGlass.opacity(0.45), in: shape)
                .uniShadow(.card)
        } else {
            content.uniGlass(in: shape).uniShadow(.floatSmall)
        }
    }

    @available(iOS 26, *)
    private var glass: Glass {
        switch prominence {
        case .standard:
            let base: Glass = colorScheme == .dark ? .clear : .regular
            return base.tint(UniColor.floatTint).interactive()
        case .subtle:
            return .clear.tint(UniColor.floatTint.opacity(0.45)).interactive()
        }
    }
}

/// The raised surface behind a selected item inside floating navigation chrome.
struct UniSelectionBubble: View {
    @Environment(\.colorScheme) private var colorScheme
    var prominence: UniGlassProminence = .standard

    var body: some View {
        if #available(iOS 26, *) {
            Capsule()
                .fill(.clear)
                .glassEffect(glass, in: Capsule())
                .uniShadow(
                    prominence == .subtle || colorScheme == .dark ? .none : .card
                )
        } else if prominence == .subtle {
            Capsule()
                .fill(tint.opacity(0.7))
        } else {
            Capsule()
                .fill(tint)
                .overlay {
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [
                                UniColor.white.opacity(colorScheme == .dark ? 0.3 : 1),
                                UniColor.white.opacity(0.2)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                }
                .uniShadow(colorScheme == .dark ? .none : .card)
        }
    }

    private var tint: Color {
        UniColor.white.opacity(colorScheme == .dark ? 0.18 : 0.9)
    }

    @available(iOS 26, *)
    private var glass: Glass {
        switch prominence {
        case .standard:
            return .regular.tint(tint).interactive()
        case .subtle:
            return .clear.tint(tint.opacity(0.65)).interactive()
        }
    }
}

extension Color {
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traits in
            UIColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
