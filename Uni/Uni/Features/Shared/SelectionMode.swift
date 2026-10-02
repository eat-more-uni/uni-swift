import SwiftUI

/// Whether a page is picking items, and which ones.
nonisolated struct SelectionState<ID: Hashable>: Equatable {
    var isActive = false
    var selected: Set<ID> = []

    mutating func enter() {
        isActive = true
        selected.removeAll()
    }

    mutating func exit() {
        isActive = false
        selected.removeAll()
    }

    /// Picks every item, or clears them all once every item is picked.
    mutating func toggleAll(of ids: [ID]) {
        if !ids.isEmpty, Set(ids).isSubset(of: selected) {
            selected.removeAll()
        } else {
            selected = Set(ids)
        }
    }

    /// Drops picks for items that are no longer on the page.
    mutating func keepOnly(_ ids: [ID]) {
        selected.formIntersection(ids)
    }

    func selectAllTitle(for ids: [ID]) -> String {
        !ids.isEmpty && Set(ids).isSubset(of: selected) ? "Deselect All" : "Select All"
    }

    func summary(noun: String) -> String {
        selected.isEmpty ? "Select \(noun)" : "\(selected.count) selected"
    }
}

/// A page's header that swaps for a selection bar while picking: the old
/// bar slides up and out as the new one slides down in.
struct SelectionHeader<Browse: View, Selecting: View>: View {
    private let isActive: Bool
    private let browse: Browse
    private let selecting: Selecting

    init(
        isActive: Bool,
        @ViewBuilder browse: () -> Browse,
        @ViewBuilder selecting: () -> Selecting
    ) {
        self.isActive = isActive
        self.browse = browse()
        self.selecting = selecting()
    }

    var body: some View {
        ZStack {
            if isActive {
                selecting
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                browse
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(height: UniTopBarMetrics.height)
        .clipped()
    }
}

/// The top bar while picking: close on the left, then a title and the
/// running count, with the page's own actions on the right.
struct SelectionBar<Title: View, Trailing: View>: View {
    private let summary: String
    private let onClose: () -> Void
    private let title: Title
    private let trailing: Trailing

    init(
        summary: String,
        onClose: @escaping () -> Void,
        @ViewBuilder title: () -> Title,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.summary = summary
        self.onClose = onClose
        self.title = title()
        self.trailing = trailing()
    }

    var body: some View {
        UniTopBar {
            HStack(spacing: UniSpace.s1) {
                UniCloseButton("Done", action: onClose)
                    .padding(.leading, -UniSpace.s2)
                VStack(alignment: .leading, spacing: 2) {
                    title
                    Text(summary)
                        .uniText(UniFont.meta)
                        .contentTransition(.numericText())
                }
                .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            trailing
        }
    }
}

/// The Select All / Deselect All pill.
struct SelectAllButton<ID: Hashable>: View {
    @Binding var selection: SelectionState<ID>
    let ids: [ID]

    var body: some View {
        UniTextButton(
            selection.selectAllTitle(for: ids),
            tint: UniColor.selected,
            style: .filled,
            widestTitle: "Deselect All"
        ) {
            selection.toggleAll(of: ids)
        }
        .disabled(ids.isEmpty)
    }
}

extension View {
    /// Swaps the navigation dock for `actions` while picking, and puts it
    /// back when picking ends or the page goes away.
    func selectionDock(isActive: Bool, actions: [UniDockAction]) -> some View {
        modifier(SelectionDock(isActive: isActive, actions: actions))
    }
}

private struct SelectionDock: ViewModifier {
    @Environment(UniDockOverride.self) private var dockOverride: UniDockOverride?

    let isActive: Bool
    let actions: [UniDockAction]

    func body(content: Content) -> some View {
        content
            .onChange(of: isActive, initial: true) { _, active in
                withAnimation(UniMotion.liquid) {
                    dockOverride?.actions = active ? actions : nil
                }
            }
            .onChange(of: actions.map(\.isEnabled)) {
                if isActive { dockOverride?.actions = actions }
            }
            .onDisappear { dockOverride?.actions = nil }
    }
}
