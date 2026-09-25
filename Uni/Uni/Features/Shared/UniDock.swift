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

    /// The smallest the dock gets, as a fraction of full size.
    private let minimumScale: CGFloat = 0.9

    var body: some View {
        UniFloatingPicker(
            selection: $selection,
            items: UniDockItem.allCases,
            systemImage: { $0.systemImage },
            title: { $0.title }
        )
        .padding(.horizontal, UniSpace.s4)
        .scaleEffect(1 - (1 - minimumScale) * compactness, anchor: .bottom)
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
@Observable
final class UniDockOverride {
    var actions: [UniDockAction]?
}

/// The action dock: the navigation dock's glass bar and metrics, carrying
/// labelled actions instead of destinations. A tapped action flashes the
/// dock's selection bubble.
struct UniActionDock: View {
    let actions: [UniDockAction]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(actions) { action in
                UniDockActionButton(action: action)
            }
        }
        .padding(UniSpace.s1)
        .uniFloatingGlass(in: Capsule())
        .padding(.horizontal, UniSpace.s4)
    }
}

private struct UniDockActionButton: View {
    @State private var taps = 0
    @State private var isFlashing = false

    let action: UniDockAction

    var body: some View {
        Button {
            taps += 1
            flash()
            action.action()
        } label: {
            HStack(spacing: UniSpace.s2) {
                Image(systemName: action.systemImage)
                    .font(.system(size: 17, weight: .regular))
                Text(action.title)
                    .font(.system(size: 14, weight: .medium))
            }
            .foregroundStyle(UniColor.tealInk)
            .opacity(action.isEnabled ? 1 : 0.4)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .contentShape(Capsule())
        }
        .buttonStyle(UniDockActionStyle(isFlashing: isFlashing))
        .disabled(!action.isEnabled)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    /// Holds the bubble a moment past the touch so a quick tap still shows it.
    private func flash() {
        isFlashing = true
        Task {
            try? await Task.sleep(for: .milliseconds(280))
            withAnimation(UniMotion.liquid) { isFlashing = false }
        }
    }
}

private struct UniDockActionStyle: ButtonStyle {
    let isFlashing: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isHighlighted = configuration.isPressed || isFlashing
        configuration.label
            .background {
                UniSelectionBubble()
                    .opacity(isHighlighted ? 1 : 0)
                    .scaleEffect(isHighlighted ? 1 : 0.9)
            }
            .scaleEffect(configuration.isPressed ? UniMotion.growScale : 1)
            .animation(UniMotion.liquid, value: isHighlighted)
    }
}

enum UniDockItem: String, CaseIterable, Identifiable {
    case kitchen
    case feed
    case pantry
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kitchen: "Kitchen"
        case .feed: "Feed"
        case .pantry: "Pantry"
        case .profile: "Profile"
        }
    }

    var systemImage: String {
        switch self {
        case .kitchen: "house"
        case .feed: "magnifyingglass"
        case .pantry: "basket"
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

/// Press feedback: a gentle scale-down, never a hue change.
struct UniPressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? UniMotion.pressScale : 1)
            .animation(UniMotion.standard, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == UniPressableButtonStyle {
    static var uniPressable: UniPressableButtonStyle { UniPressableButtonStyle() }
}
