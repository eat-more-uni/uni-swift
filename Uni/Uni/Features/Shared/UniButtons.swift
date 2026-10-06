import SwiftUI
import UIKit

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
    /// Rounds a rectangle instead of drawing a capsule.
    private let cornerRadius: CGFloat?
    private let action: () -> Void

    init(
        _ title: String,
        tint: Color,
        style: Style = .filled,
        cornerRadius: CGFloat? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.tint = tint
        self.style = style
        self.cornerRadius = cornerRadius
        self.action = action
    }

    private var shape: AnyShape {
        if let cornerRadius {
            AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            AnyShape(Capsule())
        }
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
                        shape.fill(tint)
                    } else {
                        shape.stroke(UniColor.hairlineStrong, lineWidth: 1)
                    }
                }
                .contentShape(shape)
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

/// A flat page switcher. The selected heading gets a thick underline rather
/// than a surrounding track or filled tab.
struct UniUnderlinedPicker<Option: Hashable>: View {
    @State private var width: CGFloat = 0
    @State private var landingX: CGFloat?

    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var progress: Binding<CGFloat?>? = nil
    var count: (Option) -> Int? = { _ in nil }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                HStack(spacing: UniSpace.s1) {
                    Text(title(option))
                        .font(UniFont.title1.font)
                    if let count = count(option) {
                        Text("\(count)")
                            .font(UniFont.meta.font.monospacedDigit())
                            .foregroundStyle(UniColor.gray)
                    }
                }
                .foregroundStyle(option == selection ? UniColor.ink1 : UniColor.ink3)
                .padding(.bottom, UniSpace.s2)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .accessibilityElement()
                .accessibilityLabel(title(option))
                .accessibilityAddTraits(
                    option == selection ? [.isButton, .isSelected] : .isButton
                )
                .accessibilityAction { select(option) }
            }
        }
        .overlay(alignment: .bottomLeading) {
            Rectangle()
                .fill(UniColor.ink1)
                .frame(width: underlineWidth, height: 4)
                .offset(x: underlineX)
                .allowsHitTesting(false)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            guard $0.isFinite, $0 > 0, abs(width - $0) > 0.5 else { return }
            width = $0
        }
        .contentShape(Rectangle())
        .gesture(scrubGesture)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var itemWidth: CGFloat {
        options.isEmpty ? 0 : width / CGFloat(options.count)
    }

    private var displayedProgress: CGFloat {
        if let progress = progress?.wrappedValue { return progress }
        return CGFloat(options.firstIndex(of: selection) ?? 0)
    }

    private var underlineWidth: CGFloat {
        guard !options.isEmpty else { return 0 }
        let lower = min(options.count - 1, max(0, Int(floor(displayedProgress))))
        let upper = min(options.count - 1, lower + 1)
        let fraction = displayedProgress - CGFloat(lower)
        let lowerWidth = textWidth(of: options[lower])
        let upperWidth = textWidth(of: options[upper])
        return lowerWidth + (upperWidth - lowerWidth) * fraction
    }

    private var underlineX: CGFloat {
        itemWidth * displayedProgress + itemWidth / 2 - underlineWidth / 2
    }

    private func textWidth(of option: Option) -> CGFloat {
        (title(option) as NSString).size(withAttributes: [
            .font: UIFont.systemFont(ofSize: UniFont.title1.size, weight: .semibold)
        ]).width.rounded(.up)
    }

    private var scrubGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard itemWidth > 0, !options.isEmpty else { return }
                landingX = value.location.x
                guard abs(value.translation.width) > UniSpace.s1 else { return }
                let maximum = CGFloat(options.count - 1)
                let scrubProgress = min(maximum, max(0, value.location.x / itemWidth - 0.5))
                progress?.wrappedValue = scrubProgress
            }
            .onEnded { _ in
                guard !options.isEmpty, let landingX else { return }
                let index = min(options.count - 1, max(0, Int(landingX / itemWidth)))
                progress?.wrappedValue = nil
                self.landingX = nil
                select(options[index])
            }
    }

    private func select(_ option: Option) {
        guard option != selection else { return }
        withAnimation(UniMotion.glide) { selection = option }
    }
}

/// The dock's way back into cook mode: a white disc, in light and dark
/// alike, with the mascot idling in it, now and then snacking or turning.
/// It ponders while the dock shrinks, and steps out while another mascot is
/// in view. With a timer running, a terracotta ring around the mascot
/// drains with it; paused, the mascot gives way to a pause glyph; when a
/// timer is up, the mascot keeps jumping until it's dismissed.
struct UniDockPlayButton: View {
    /// The soonest timer, as the button shows it.
    enum Timer: Equatable {
        case running(endsAt: Date, duration: TimeInterval)
        case paused(fraction: Double)
        case done
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.uniMascotStage) private var stage
    @Environment(\.uniMascotIsOnScreen) private var isOnScreen
    @State private var taps = 0
    @State private var isBreathing = false
    @State private var isMascotAway = false
    @State private var idleMoment: UniMascotCue?

    let title: String
    var timer: Timer?
    /// The mascot ponders, as while the dock shrinks on a scroll down.
    var isThinking = false
    let action: () -> Void

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isCounting)) { context in
                disc(at: context.date)
            }
            .frame(width: Self.side, height: Self.side)
            .contentShape(Circle())
        }
        .buttonStyle(UniShrinkStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .sensoryFeedback(.warning, trigger: timer == .done) { _, isDone in isDone }
        .accessibilityLabel(title)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { isBreathing = true }
        }
        .task(id: stage?.isTaken ?? false) { await stepAside(stage?.isTaken ?? false) }
        .task(id: isIdle) { await fidget() }
    }

    private var isIdle: Bool {
        !isThinking && !isMascotAway && timer != .done
    }

    /// Leaves a beat before stepping out, so a mascot that only flashes by
    /// elsewhere doesn't blink this one away.
    private func stepAside(_ isTaken: Bool) async {
        if isTaken {
            try? await Task.sleep(for: Self.stepAsideDelay)
            guard !Task.isCancelled else { return }
        }
        withAnimation(.easeInOut(duration: 0.35)) { isMascotAway = isTaken }
    }

    /// While idle, the mascot snacks or turns at random intervals.
    private func fidget() async {
        guard isIdle else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Double.random(in: Self.fidgetInterval)))
            guard !Task.isCancelled else { return }
            idleMoment = UniMascotCue(Bool.random() ? .eat : .turn)
        }
    }

    private var isCounting: Bool {
        if case .running = timer { true } else { false }
    }

    private func disc(at now: Date) -> some View {
        ZStack {
            Circle()
                .fill(UniColor.terracotta.opacity(0.35))
                .scaleEffect(isBreathing ? 1.28 : 1)
                .opacity(isBreathing && timer != nil ? 0 : timer == .done ? 0.6 : 0)
            Circle().fill(UniColor.white)

            if let fraction = fraction(at: now) {
                Circle()
                    .stroke(UniColor.terracotta.opacity(0.25), lineWidth: 2.5)
                    .padding(3)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(UniColor.terracotta, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(3)
            }

            if case .paused = timer {
                Image(systemName: "pause.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(UniColor.terracotta)
            } else {
                UniMascot(
                    size: Self.mascotSize,
                    activity: isThinking ? .thinking : .idle,
                    cue: idleMoment,
                    loop: timer == .done ? .timerDone : nil,
                    takesStage: false
                )
                .opacity(isMascotAway ? 0 : 1)
                .environment(\.uniMascotIsOnScreen, isOnScreen && !isMascotAway)
            }
        }
    }

    private func fraction(at now: Date) -> Double? {
        switch timer {
        case let .running(endsAt, duration):
            guard duration > 0 else { return 0 }
            return max(0, min(1, endsAt.timeIntervalSince(now) / duration))
        case let .paused(fraction):
            return fraction
        case .done, nil:
            return nil
        }
    }

    /// A dock item's height, so it sits inside the dock's glass.
    static let side = UniDockMetrics.itemHeight
    /// The mascot fits inside the timer ring.
    private static let mascotSize: CGFloat = 20
    private static let stepAsideDelay: Duration = .milliseconds(600)
    /// Seconds between the idle mascot's snacks and turns.
    private static let fidgetInterval: ClosedRange<Double> = 10...20
}

/// A screen's main action, like Cook: a filled capsule with a symbol and a
/// short verb, sized to its label.
struct UniActionButton: View {
    enum Size {
        case regular
        case small

        var height: CGFloat { self == .regular ? 44 : 38 }
        var iconSize: CGFloat { self == .regular ? 15 : 13 }
        var font: Font { self == .regular ? UniFont.button.font : UniFont.buttonSmall.font }
    }

    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    let title: String
    let systemImage: String
    var tint: Color = UniColor.terracotta
    var size: Size = .regular
    let action: () -> Void

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            HStack(spacing: UniSpace.s2) {
                Image(systemName: systemImage)
                    .font(.system(size: size.iconSize, weight: .bold))
                Text(title)
                    .font(size.font)
                    .lineLimit(1)
            }
            .foregroundStyle(UniColor.white)
            .padding(.horizontal, UniSpace.s4)
            .frame(height: size.height)
            .background(tint, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(UniGrowStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
    }
}

/// An outlined symbol that fills in `tint` while on, like Save. It springs
/// and ticks as it changes.
struct UniToggleIconButton: View {
    let title: String
    /// What VoiceOver reads while on, like "Saved".
    let onTitle: String
    let systemImage: String
    let isOn: Bool
    var tint: Color = UniColor.selected
    var iconSize: CGFloat = 22
    var side: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .symbolVariant(isOn ? .fill : .none)
                .font(.system(size: iconSize, weight: .regular))
                .foregroundStyle(isOn ? tint : UniColor.action)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isOn)
                .frame(width: side, height: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(UniGrowStyle())
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(isOn ? onTitle : title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
    /// Inset from a photo's corner.
    static let inset = UniSpace.s2
    static let cornerRadius = UniRadius.sm
}

/// A frosted rounded square for chrome that floats over a photo, like a
/// recipe's back, save and options buttons.
struct UniFloatingButton<Glyph: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    private let title: String
    private let filled: Bool
    private let action: () -> Void
    private let glyph: Glyph

    init(
        _ title: String,
        filled: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder glyph: () -> Glyph
    ) {
        self.title = title
        self.filled = filled
        self.action = action
        self.glyph = glyph()
    }

    @ViewBuilder
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UniFloatingButtonMetrics.cornerRadius)
        if filled {
            button(shape: shape)
                .background(UniColor.selectionHighlight, in: shape)
                .uniShadow(.floatSmall)
        } else {
            button(shape: shape)
                .uniGlass(in: shape)
                .uniShadow(.floatSmall)
        }
    }

    private func button(shape: RoundedRectangle) -> some View {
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
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityLabel(title)
    }
}

extension UniFloatingButton where Glyph == UniFloatingSymbol {
    init(_ title: String, systemImage: String, filled: Bool = false, action: @escaping () -> Void) {
        self.init(title, filled: filled, action: action) { UniFloatingSymbol(systemImage: systemImage) }
    }
}

/// A compact floating action whose icon and label share one rounded rectangle.
/// Its height is fixed while its width follows the label.
struct UniLabeledIconButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    let title: String
    let systemImage: String
    var tint = UniColor.action
    var filled = false
    let action: () -> Void

    @ViewBuilder
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UniFloatingButtonMetrics.cornerRadius)
        if filled {
            button(shape: shape)
                .background(UniColor.selectionHighlight, in: shape)
                .uniShadow(.floatSmall)
        } else {
            button(shape: shape)
                .uniGlass(in: shape)
                .uniShadow(.floatSmall)
        }
    }

    private func button(shape: RoundedRectangle) -> some View {
        Button {
            taps += 1
            action()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .symbolVariant(.fill)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, UniSpace.s2)
            .frame(minWidth: 52)
            .frame(height: 56)
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(UniShrinkStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityLabel(title)
    }
}

/// A text action in the same floating chrome as an icon button.
struct UniFloatingTextButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var taps = 0

    let title: String
    var tint: Color = UniColor.action
    var filled = false
    var widestTitle: String?
    let action: () -> Void

    init(
        _ title: String,
        tint: Color = UniColor.action,
        filled: Bool = false,
        widestTitle: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.tint = tint
        self.filled = filled
        self.widestTitle = widestTitle
        self.action = action
    }

    @ViewBuilder
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UniFloatingButtonMetrics.cornerRadius)
        if filled {
            button
                .background(tint, in: shape)
                .uniShadow(.floatSmall)
        } else {
            button
                .uniGlass(in: shape)
                .uniShadow(.floatSmall)
        }
    }

    private var button: some View {
        Button {
            taps += 1
            action()
        } label: {
            ZStack {
                if let widestTitle {
                    Text(widestTitle).hidden()
                }
                Text(title)
            }
                .font(UniFont.buttonSmall.font)
                .foregroundStyle(filled ? UniColor.white : tint)
                .padding(.horizontal, UniSpace.s3)
                .frame(height: UniFloatingButtonMetrics.size)
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(UniShrinkStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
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
