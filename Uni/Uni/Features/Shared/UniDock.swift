import SwiftUI

/// The navigation dock: a floating bar of icon-only destinations spanning the
/// bottom of the screen.
///
/// Tap an icon to go there, or drag across the bar to scrub between
/// destinations the way the system tab bar does.
struct UniDock: View {
    @Binding var selection: UniDockItem
    /// 0 is full size; 1 is fully shrunk while the cook scrolls down.
    var compactness: CGFloat = 0
    /// Shown in place of the profile icon when the cook has one.
    var profilePhoto: URL?
    /// Goes back to the cook mode in progress; nil while there's none.
    var resumeCooking: (() -> Void)?
    var resumeTitle = "Back to cook mode"
    /// The soonest cook mode timer, shown around the play glyph.
    var cookTimer: UniDockPlayButton.Timer?

    /// The smallest the dock gets, as a fraction of full size.
    private let minimumScale: CGFloat = 0.9

    var body: some View {
        Group {
            if let resumeCooking {
                // Cook mode shares the dock's glass but isn't a destination:
                // a divider keeps it apart, and scrubbing never reaches it.
                HStack(spacing: 0) {
                    UniDockPlayButton(
                        title: resumeTitle,
                        timer: cookTimer,
                        isThinking: compactness > 0.5,
                        action: resumeCooking
                    )
                        .padding(UniDockMetrics.inset)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                    Capsule()
                        .fill(UniColor.hairlineStrong)
                        .frame(width: 1, height: UniDockMetrics.itemHeight * 0.6)
                    picker(drawsGlass: false)
                }
                .uniDockGlass(in: Capsule())
            } else {
                picker(drawsGlass: true)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.72), value: resumeCooking == nil)
        .padding(.horizontal, UniSpace.s4)
        .scaleEffect(1 - (1 - minimumScale) * compactness, anchor: .bottom)
    }

    private func picker(drawsGlass: Bool) -> some View {
        UniFloatingPicker(
            selection: $selection,
            items: UniDockItem.allCases,
            systemImage: { $0.systemImage },
            title: { $0.title },
            photo: { $0 == .profile ? profilePhoto : nil },
            drawsGlass: drawsGlass
        )
    }
}

/// A screen's own actions, shown in place of the navigation dock while the
/// screen is in a mode that needs them, like selecting recipes.
struct UniDockAction: Identifiable {
    let title: String
    let systemImage: String
    var isEnabled = true
    let action: () -> Void

    var id: String { title }
}

/// Lets a screen swap the navigation dock for its own actions. Setting
/// `actions` to nil brings the navigation dock back.
///
/// Screens can also send whichever dock is showing off the bottom of the
/// screen. It stays away while any of them asks, so one screen letting go
/// doesn't bring it back over another.
@Observable
final class UniDockOverride {
    var actions: [UniDockAction]?
    private var hiders: Set<AnyHashable> = []

    var isHidden: Bool { !hiders.isEmpty }

    func hide(for hider: AnyHashable) {
        hiders.insert(hider)
    }

    func show(for hider: AnyHashable) {
        hiders.remove(hider)
    }
}

private struct HidesDock: ViewModifier {
    @Environment(UniDockOverride.self) private var dock: UniDockOverride?
    @State private var hider = UUID()
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard isActive else { return }
                withAnimation(.smooth(duration: 0.35)) { dock?.hide(for: hider) }
            }
            .onDisappear {
                withAnimation(.smooth(duration: 0.35)) { dock?.show(for: hider) }
            }
    }
}

extension View {
    /// Sends the dock away while this screen shows.
    func hidesDock(_ isActive: Bool = true) -> some View {
        modifier(HidesDock(isActive: isActive))
    }
}

/// Screen actions in the dock's space: compact labeled floating buttons.
struct UniActionDock: View {
    let actions: [UniDockAction]

    var body: some View {
        HStack(spacing: UniSpace.s3) {
            ForEach(actions) { action in
                UniDockActionButton(action: action)
            }
        }
        .padding(.horizontal, UniSpace.s4)
    }
}

/// A text-only dock for moving between the steps of a focused workflow.
/// The bound selection can also be driven by a paging container.
struct UniPageDock<Option: Hashable>: View {
    @Binding var selection: Option
    @State private var width: CGFloat = 0
    @State private var scrubX: CGFloat?
    @State private var landingX: CGFloat?

    let options: [Option]
    let title: (Option) -> String
    var scrubProgress: Binding<CGFloat?>? = nil

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Text(title(option))
                    .font(UniFont.buttonSmall.font)
                    .foregroundStyle(option == target ? UniColor.ink1 : UniColor.ink3)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: UniDockMetrics.itemHeight)
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityLabel(title(option))
                    .accessibilityAddTraits(
                        option == selection ? [.isButton, .isSelected] : .isButton
                    )
                    .accessibilityAction {
                        withAnimation(UniMotion.glide) { selection = option }
                    }
            }
        }
        .padding(UniDockMetrics.inset)
        .background(alignment: .leading) { selectionBubble }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            guard $0.isFinite, $0 > 0, abs(width - $0) > 0.5 else { return }
            width = $0
        }
        .contentShape(Capsule())
        .gesture(scrubGesture)
        .uniDockGlass(in: Capsule())
        .padding(.horizontal, UniSpace.s4)
        .sensoryFeedback(.selection, trigger: target)
    }

    private var itemWidth: CGFloat {
        guard !options.isEmpty else { return 0 }
        return max(0, width - UniDockMetrics.inset * 2) / CGFloat(options.count)
    }

    private var target: Option {
        guard let scrubX, itemWidth > 0 else { return selection }
        let index = Int((scrubX - UniDockMetrics.inset) / itemWidth)
        return options[min(options.count - 1, max(0, index))]
    }

    private var selectionBubble: some View {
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
                inset + itemWidth * CGFloat(options.count - 1)
            )
        }
        let index = options.firstIndex(of: selection) ?? 0
        return inset + itemWidth * CGFloat(index)
    }

    private var scrubGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                landingX = value.location.x
                guard abs(value.translation.width) > UniSpace.s1 else { return }
                scrubX = value.location.x
                scrubProgress?.wrappedValue = progress(at: value.location.x)
            }
            .onEnded { _ in
                let landed = option(at: landingX) ?? selection
                withAnimation(UniMotion.glide) {
                    selection = landed
                    scrubProgress?.wrappedValue = nil
                    scrubX = nil
                    landingX = nil
                }
            }
    }

    private func progress(at x: CGFloat) -> CGFloat {
        guard itemWidth > 0, !options.isEmpty else { return 0 }
        let maximum = CGFloat(options.count - 1)
        return min(maximum, max(0, (x - UniDockMetrics.inset) / itemWidth - 0.5))
    }

    private func option(at x: CGFloat?) -> Option? {
        guard let x, itemWidth > 0, !options.isEmpty else { return nil }
        let index = Int((x - UniDockMetrics.inset) / itemWidth)
        return options[min(options.count - 1, max(0, index))]
    }
}

private struct UniDockActionButton: View {
    let action: UniDockAction

    var body: some View {
        UniLabeledIconButton(
            title: action.title,
            systemImage: action.systemImage,
            action: action.action
        )
        .disabled(!action.isEnabled)
    }
}

enum UniDockItem: String, CaseIterable, Identifiable {
    case kitchen
    case feed
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kitchen: "Kitchen"
        case .feed: "Feed"
        case .profile: "Profile"
        }
    }

    var systemImage: String {
        switch self {
        case .kitchen: "house"
        case .feed: "square.stack"
        case .profile: "person.crop.circle"
        }
    }
}

/// Shrinks the dock as the cook scrolls down and restores it on the way up,
/// in proportion to how far they scroll rather than snapping between sizes.
@Observable
final class DockScrollState {
    private(set) var compactness: CGFloat = 0
    private var lastOffset: CGFloat?
    private var lastSource: AnyHashable?

    /// Scroll distance, in points, that takes the dock from full to shrunk.
    private let travel: CGFloat = 80

    /// - Parameter source: identifies the scroll view reporting. Offsets from
    ///   different screens are unrelated, so the first report from a new one
    ///   only establishes a baseline.
    func scrolled(to offset: CGFloat, from source: AnyHashable) {
        // Pulling past the top and springing back is not scrolling down.
        let offset = max(0, offset)
        defer {
            lastOffset = offset
            lastSource = source
        }

        guard offset > 0 else {
            compactness = 0
            return
        }
        guard let lastOffset, lastSource == source else { return }

        compactness = min(1, max(0, compactness + (offset - lastOffset) / travel))
    }

    func reset() {
        compactness = 0
        lastOffset = nil
        lastSource = nil
    }
}

private struct DockScrollTracking: ViewModifier {
    @Environment(DockScrollState.self) private var dock: DockScrollState?
    @State private var source = UUID()

    func body(content: Content) -> some View {
        if #available(iOS 18, *), let dock {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, offset in
                    dock.scrolled(to: offset, from: source)
                }
                .onAppear {
                    withAnimation(UniMotion.glide) { dock.reset() }
                }
        } else {
            content
        }
    }
}

extension View {
    /// Lets this scroll view shrink the dock. Needs iOS 18; earlier systems
    /// keep a fixed-size dock.
    func dockScrollTracking() -> some View {
        modifier(DockScrollTracking())
    }
}

// MARK: - Swiping between dock destinations

extension EnvironmentValues {
    /// Moves the dock one destination along: +1 for the next, -1 for the
    /// previous. Nil where there is no dock.
    @Entry var dockStep: ((Int) -> Void)? = nil
}

/// Frames, in global space, of horizontal scrollers that keep their own
/// swipes.
private struct DockSwipeExclusionsKey: PreferenceKey {
    static let defaultValue: [CGRect] = []

    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

private struct DockSwipeNavigation: ViewModifier {
    @Environment(\.dockStep) private var dockStep
    @State private var exclusions: [CGRect] = []

    /// How far, in points, a mostly-sideways swipe travels before it counts.
    private let threshold: CGFloat = 70

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(DockSwipeExclusionsKey.self) { exclusions = $0 }
            .simultaneousGesture(
                DragGesture(minimumDistance: 24, coordinateSpace: .global)
                    .onEnded { value in
                        guard let dockStep,
                              !exclusions.contains(where: { $0.contains(value.startLocation) })
                        else { return }
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard abs(dx) > threshold, abs(dx) > abs(dy) * 2 else { return }
                        dockStep(dx < 0 ? 1 : -1)
                    }
            )
    }
}

extension View {
    /// Lets a sideways swipe on this screen move to the neighbouring dock
    /// destination. Put it on a destination's root screen only, so pushed
    /// screens keep the system back swipe.
    func dockSwipeNavigation() -> some View {
        modifier(DockSwipeNavigation())
    }

    /// Keeps sideways swipes inside this horizontal scroller for scrolling.
    func dockSwipeExcluded() -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: DockSwipeExclusionsKey.self,
                    value: [proxy.frame(in: .global)]
                )
            }
        }
    }
}
