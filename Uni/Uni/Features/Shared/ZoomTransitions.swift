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
    func zoomDestination(id: some Hashable, in namespace: Namespace.ID) -> some View {
        modifier(ZoomDestination(id: id, namespace: namespace))
    }
}

private struct ZoomDestination<ID: Hashable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *), !reduceMotion {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
    }
}

/// A tap that squeezes the view in, springs it slightly past full size,
/// then acts, so a zoom starts from a cover that is already opening.
private struct ContractExpandTap: ViewModifier {
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat = 1
    @State private var openingTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .onTapGesture { open() }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
            .onDisappear {
                openingTask?.cancel()
                openingTask = nil
                scale = 1
            }
    }

    private func open() {
        guard openingTask == nil else { return }
        openingTask = Task { @MainActor in
            defer {
                scale = 1
                openingTask = nil
            }
            guard !Task.isCancelled else { return }
            if !reduceMotion {
                withAnimation(UniMotion.contract) { scale = UniMotion.contractScale }
                do { try await Task.sleep(for: UniMotion.contractDuration) } catch { return }
                withAnimation(UniMotion.expand) { scale = UniMotion.expandScale }
                do { try await Task.sleep(for: UniMotion.expandLead) } catch { return }
            }
            action()
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}

extension View {
    /// Opens something with a contract-expand pulse before `action` runs.
    func contractExpandTap(perform action: @escaping () -> Void) -> some View {
        modifier(ContractExpandTap(action: action))
    }
}
