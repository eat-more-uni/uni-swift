import SwiftUI

/// The navigation dock: a floating bar of icon-only destinations spanning the
/// bottom of the screen, with the create button beside it as its own circle.
///
/// Tap an icon to go there, or drag across the bar to scrub between
/// destinations the way the system tab bar does.
struct UniDock: View {
    @Binding var selection: UniDockItem
    /// 0 is full size; 1 is fully shrunk while the cook scrolls down.
    var compactness: CGFloat = 0
    let onCreate: () -> Void

    private let inset: CGFloat = UniSpace.s1
    private let itemHeight: CGFloat = 40
    private let iconSize: CGFloat = 19
    private var barHeight: CGFloat { itemHeight + inset * 2 }
    /// The smallest the dock gets, as a fraction of full size.
    private let minimumScale: CGFloat = 0.9

    var body: some View {
        glassGroup {
            HStack(spacing: UniSpace.s2) {
                tabBar
                createButton
            }
        }
        .padding(.horizontal, UniSpace.s4)
        .scaleEffect(1 - (1 - minimumScale) * compactness, anchor: .bottom)
    }

    /// Lets neighbouring glass shapes blend and morph as one surface on iOS 26.
    @ViewBuilder
    private func glassGroup(@ViewBuilder content: () -> some View) -> some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: UniSpace.s2) { content() }
        } else {
            content()
        }
    }

    private var tabBar: some View {
        UniFloatingPicker(
            selection: $selection,
            items: UniDockItem.allCases,
            itemHeight: itemHeight,
            iconSize: iconSize,
            inset: inset,
            systemImage: { $0.systemImage },
            title: { $0.title }
        )
    }

    private var createButton: some View {
        Button(action: onCreate) {
            Image(systemName: "plus")
                .font(.system(size: iconSize + 1, weight: .medium))
                .foregroundStyle(UniColor.terracotta)
                .frame(width: barHeight, height: barHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.uniPressable)
        .uniFloatingGlass(in: Circle())
        .accessibilityLabel("New")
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
