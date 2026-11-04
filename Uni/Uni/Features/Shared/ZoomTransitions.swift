import SwiftUI

extension View {
    /// Marks this view as where a zoom navigation starts. Needs iOS 18;
    /// earlier systems push without a zoom.
    @ViewBuilder
    func zoomSource(id: some Hashable, in namespace: Namespace.ID?) -> some View {
        if #available(iOS 18, *), let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// Zooms this destination out of the view marked with `zoomSource`.
    @ViewBuilder
    func zoomDestination(id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}

/// A tap that squeezes the view in, springs it slightly past full size,
/// then acts, so a zoom starts from a cover that is already opening.
private struct ContractExpandTap: ViewModifier {
    let action: () -> Void

    @State private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .onTapGesture { open() }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }

    private func open() {
        Task { @MainActor in
            withAnimation(UniMotion.contract) { scale = UniMotion.contractScale }
            try? await Task.sleep(for: UniMotion.contractDuration)
            withAnimation(UniMotion.expand) { scale = UniMotion.expandScale }
            try? await Task.sleep(for: UniMotion.expandLead)
            action()
            try? await Task.sleep(for: .milliseconds(500))
            scale = 1
        }
    }
}

extension View {
    /// Opens something with a contract-expand pulse before `action` runs.
    func contractExpandTap(perform action: @escaping () -> Void) -> some View {
        modifier(ContractExpandTap(action: action))
    }
}
