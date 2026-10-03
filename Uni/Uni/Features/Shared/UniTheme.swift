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
    /// The page behind everything: warm off-white in light, near-black in
    /// dark, so glass chrome has something to refract against.
    static let canvas = Color(light: Color(hex: 0xEFECE5), dark: Color(hex: 0x121212))
    /// The other mode's canvas, for text that should read as the page's opposite.
    static let canvasInverse = Color(light: Color(hex: 0x121212), dark: Color(hex: 0xEFECE5))
    static let surfaceWarmLight = Color(hex: 0xF7F5F0)
    static let surfaceWarm = Color(light: surfaceWarmLight, dark: Color(hex: 0x1D1C1A))
    static let surfaceWarm2 = Color(light: Color(hex: 0xE5E2DA), dark: Color(hex: 0x282624))

    static let ink1 = Color(light: Color(hex: 0x1C1A17), dark: Color(hex: 0xF7F5F1))
    static let ink2 = Color(light: Color(hex: 0x3D3A35), dark: Color(hex: 0xE2DED7))
    static let ink3 = Color(light: Color(hex: 0x6B6A63), dark: Color(hex: 0xB3AFA6))
    static let gray = Color(light: Color(hex: 0x888780), dark: Color(hex: 0x918D85))
    static let hairline = Color(light: Color(hex: 0xDEDAD2), dark: Color(hex: 0x2C2B29))
    static let hairlineStrong = Color(light: Color(hex: 0xCFCBC2), dark: Color(hex: 0x3D3B38))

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
    /// Marks the selected item: the dock and view-toggle bubble, and the
    /// selected tag.
    static let selectionHighlight = Color(light: Color(hex: 0xDAD8D3), dark: Color(hex: 0x4A4A4A))
    /// Unselected dock icons.
    static let dockIcon = Color(light: ink3, dark: Color.white.opacity(0.72))
    /// Dock icons: solid white on the dark frost, ink on the light one.
    static let dockIconSolid = Color(light: ink1, dark: white)
    /// Tints the docks' glass toward frost so it reads as a solid bar
    /// rather than a clear lens.
    static let dockFrostOpacity: Double = 0.73

    // MARK: Roles. Views use these, not the palette above.

    /// Neutral actions: "+", the edit checkmark, back and close.
    static let action = ink1
    /// Brand and "you are here": the selected profile ring, the drafts badge.
    static let active = terracotta
    /// Picked items: selection checks and borders, Select All.
    static let selected = teal
    /// The selected color used as text or icons.
    static let selectedInk = tealInk
    /// An ingredient chip in step text: a warm neutral pill with ink words.
    /// Not teal, which means selected.
    static let ingredientChip = Color(light: Color(hex: 0xE5E2DA), dark: Color(hex: 0x34322F))
    static let ingredientChipText = ink1
    /// A timer chip: the only accent in a step, since terracotta and teal
    /// never share a control. Its timer icon tells it apart without color.
    static let timerChip = terracottaWash
    static let timerChipText = terracottaInk
    /// Deleting. Text and outlines only, never a fill.
    static let destructive = Color(light: Color(hex: 0xC8432F), dark: Color(hex: 0xF0705C))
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
    /// Kitchen's top bar sliding and fading away or back on scroll.
    static let reveal = Animation.smooth(duration: 0.45)
    /// Carries the dock's glass bubble between destinations with a slight
    /// liquid settle — the one place outside the pop that may overshoot.
    static let liquid = Animation.spring(duration: page, bounce: 0.18)
    /// A folder's cover recipes flying from the mosaic to their places. The
    /// flight starts while the zoom is still opening, so the two read as one
    /// motion.
    static let scatter = Animation.spring(duration: 0.42, bounce: 0.16)
    /// A folder cover squeezing in when tapped, then springing a little past
    /// full size as its zoom begins.
    static let contract = Animation.easeOut(duration: 0.08)
    static let contractDuration: Duration = .milliseconds(80)
    static let contractScale: CGFloat = 0.93
    static let expand = Animation.spring(duration: 0.26, bounce: 0.45)
    static let expandScale: CGFloat = 1.03
    static let expandLead: Duration = .milliseconds(90)
    static let scatterDelay: Duration = .milliseconds(90)
    static let scatterDuration: Duration = .milliseconds(460)
    /// A top sheet dropping into place, and lifting away.
    static let drop = Animation.spring(duration: 0.38, bounce: 0.12)
    static let lift = Animation.easeIn(duration: 0.24)
    /// Reserved for the like / save / cooked fill. Nothing else overshoots.
    static let pop = Animation.timingCurve(0.34, 1.56, 0.64, 1, duration: state)

    static let pressScale: CGFloat = 0.98
    static let growScale: CGFloat = 1.08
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
    let design: Font.Design

    init(
        size: CGFloat,
        weight: Font.Weight,
        tracking: CGFloat = 0,
        color: Color = UniColor.ink2,
        uppercase: Bool = false,
        design: Font.Design = .default
    ) {
        self.size = size
        self.weight = weight
        self.tracking = tracking
        self.color = color
        self.uppercase = uppercase
        self.design = design
    }

    var font: Font { .system(size: size, weight: weight, design: design) }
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
    /// Headings that divide a page into sections, like Folders and Recipes.
    static let section = UniTextStyle(
        size: 26, weight: .bold, tracking: 26 * tight, color: UniColor.canvasInverse
    )
    static let title2 = UniTextStyle(
        size: 17, weight: .semibold, color: UniColor.ink1
    )
    static let body = UniTextStyle(size: 16, weight: .regular)
    static let bodySmall = UniTextStyle(size: 14, weight: .regular)
    static let label = UniTextStyle(size: 14, weight: .medium)
    static let meta = UniTextStyle(size: 12, weight: .medium, color: UniColor.gray)
    /// The title line of a panel.
    static let sheetTitle = UniTextStyle(size: 17, weight: .semibold, color: UniColor.ink1)
    /// A recipe's title in a list row.
    static let rowTitle = UniTextStyle(size: 15, weight: .medium, color: UniColor.ink1)
    /// A recipe's title under a gallery cover.
    static let cardTitle = UniTextStyle(size: 13, weight: .medium, color: UniColor.ink1)
    /// The source site under a gallery cover.
    static let cardMeta = UniTextStyle(size: 10, weight: .medium, color: UniColor.gray)
    /// Panel buttons.
    static let button = UniTextStyle(size: 15, weight: .semibold)
    /// Pill buttons in a top bar, and plain text buttons.
    static let buttonSmall = UniTextStyle(size: 14, weight: .semibold)
    static let buttonPlain = UniTextStyle(size: 16, weight: .semibold)
    /// Labels under action dock icons.
    static let dockLabel = UniTextStyle(size: 10, weight: .medium)
    /// Counts on folder covers and the drafts preview.
    static let badge = UniTextStyle(size: 13, weight: .semibold, design: .rounded)
    /// Filter tags in Kitchen's tag bar.
    static let tag = UniTextStyle(size: 13, weight: .medium)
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
    func uniFloatingGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(UniFloatingGlass(shape: shape))
    }

    /// The docks' glass: frosted and mostly opaque, so icons stay crisp over
    /// busy photos.
    func uniDockGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(UniDockGlass(shape: shape))
    }
}

private struct UniDockGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(frost).interactive(), in: shape)
        } else {
            content
                .background(frost, in: shape)
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(UniColor.floatGlassEdge, lineWidth: 1))
                .uniShadow(.floatSmall)
        }
    }

    /// Resolved per scheme, for the same reason as `UniSelectionBubble`.
    private var frost: Color {
        colorScheme == .dark
            ? Color(hex: 0x1D1C1A).opacity(UniColor.dockFrostOpacity)
            : UniColor.surfaceWarmLight.opacity(UniColor.dockFrostOpacity)
    }
}

/// One glass style for every piece of floating chrome.
private struct UniFloatingGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(glass, in: shape)
        } else {
            content.uniGlass(in: shape).uniShadow(.floatSmall)
        }
    }

    @available(iOS 26, *)
    private var glass: Glass {
        let base: Glass = colorScheme == .dark ? .clear : .regular
        return base.tint(UniColor.floatTint).interactive()
    }
}

extension View {
    /// Puts the Uni canvas behind a screen, lists and forms included. On
    /// iOS 18 it also replaces the navigation container's own background so
    /// pushes keep the colour.
    @ViewBuilder
    func uniCanvasBackground() -> some View {
        let screen = scrollContentBackground(.hidden)
            .background(UniColor.canvas.ignoresSafeArea())
        if #available(iOS 18, *) {
            screen.containerBackground(UniColor.canvas, for: .navigation)
        } else {
            screen
        }
    }
}

/// The pill behind a selected item in the docks. Resolved from the color
/// scheme directly: a dynamic color inside the dock's glass keeps its old
/// value until something else redraws the dock.
struct UniSelectionBubble: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Capsule()
            .fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color(hex: 0x1C1A17).opacity(0.10))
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
