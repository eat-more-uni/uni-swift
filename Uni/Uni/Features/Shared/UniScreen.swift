import SwiftUI

/// What a screen or a region of one says when it has nothing to show.
struct UniEmptyState {
    struct Action {
        let title: String
        let perform: () -> Void
    }

    /// The mascot shown in place of the symbol.
    struct Mascot {
        var activity: UniMascotActivity = .idle
        var entrance: UniMascotMoment?
        /// Whether it asks the dock's mascot to step aside.
        var takesStage = true
    }

    let title: String
    var message: String?
    var systemImage: String?
    var action: Action?
    var secondaryAction: Action?
    var mascot: Mascot?
}

/// The frame for every top-level page: a header, the canvas, and
/// optionally the sideways swipe between dock tabs. With an `empty` state
/// it shows that instead of the content.
struct UniScreen<Header: View, Content: View>: View {
    private let swipesBetweenTabs: Bool
    private let empty: UniEmptyState?
    private let header: Header
    private let content: Content

    init(
        swipesBetweenTabs: Bool = false,
        empty: UniEmptyState? = nil,
        @ViewBuilder header: () -> Header,
        @ViewBuilder content: () -> Content
    ) {
        self.swipesBetweenTabs = swipesBetweenTabs
        self.empty = empty
        self.header = header()
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Group {
                if let empty {
                    UniEmptyStateView(state: empty)
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .uniCanvasBackground()
        .toolbar(.hidden, for: .navigationBar)
        .modifier(DockSwipe(isEnabled: swipesBetweenTabs))
    }
}

extension UniScreen {
    /// A screen headed by its title, with an optional back button and
    /// trailing actions.
    init<Trailing: View>(
        _ title: String,
        showsBack: Bool = false,
        swipesBetweenTabs: Bool = false,
        empty: UniEmptyState? = nil,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) where Header == UniTopBar<UniScreenTitle, Trailing> {
        self.init(swipesBetweenTabs: swipesBetweenTabs, empty: empty) {
            UniTopBar {
                UniScreenTitle(title: title, showsBack: showsBack)
            } trailing: {
                trailing()
            }
        } content: {
            content()
        }
    }

    /// A screen headed by its title alone.
    init(
        _ title: String,
        showsBack: Bool = false,
        swipesBetweenTabs: Bool = false,
        empty: UniEmptyState? = nil,
        @ViewBuilder content: () -> Content
    ) where Header == UniTopBar<UniScreenTitle, EmptyView> {
        self.init(title, showsBack: showsBack, swipesBetweenTabs: swipesBetweenTabs, empty: empty) {
            EmptyView()
        } content: {
            content()
        }
    }
}

/// A screen's name in its top bar, after a back button when it has one.
struct UniScreenTitle: View {
    let title: String
    let showsBack: Bool

    var body: some View {
        HStack(spacing: UniSpace.s1) {
            if showsBack {
                UniBackButton()
                    .padding(.leading, -UniSpace.s2)
            }
            Text(title)
                .uniText(UniFont.section)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

extension View {
    /// Shows `state` in place of this region while `isEmpty`, for a region
    /// that sits under other content, like Kitchen's recipes below its
    /// folders. Whole screens pass `empty` to `UniScreen` instead.
    @ViewBuilder
    func uniEmptyState(_ state: UniEmptyState, when isEmpty: Bool) -> some View {
        if isEmpty {
            UniEmptyStateView(state: state)
        } else {
            self
        }
    }
}

/// The one look for having nothing to show.
private struct UniEmptyStateView: View {
    let state: UniEmptyState

    var body: some View {
        VStack(spacing: UniSpace.s3) {
            if let mascot = state.mascot {
                UniMascot(size: 72, activity: mascot.activity, entrance: mascot.entrance, takesStage: mascot.takesStage)
                    .padding(.vertical, UniSpace.s5)
            } else if let systemImage = state.systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(UniColor.gray)
                    .padding(.bottom, UniSpace.s1)
            }
            Text(state.title)
                .uniText(UniFont.title2)
                .multilineTextAlignment(.center)
            if let message = state.message {
                Text(message)
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.ink3)
                    .multilineTextAlignment(.center)
            }
            if state.action != nil || state.secondaryAction != nil {
                HStack(spacing: UniSpace.s3) {
                    if let action = state.action {
                        UniTextButton(action.title, style: .filled, action: action.perform)
                    }
                    if let secondary = state.secondaryAction {
                        UniTextButton(secondary.title, tint: UniColor.action, action: secondary.perform)
                    }
                }
                .padding(.top, UniSpace.s2)
            }
        }
        .padding(.horizontal, UniSpace.s8)
        .padding(.top, UniSpace.s10)
        .frame(maxWidth: .infinity)
    }
}

private struct DockSwipe: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.dockSwipeNavigation()
        } else {
            content
        }
    }
}
