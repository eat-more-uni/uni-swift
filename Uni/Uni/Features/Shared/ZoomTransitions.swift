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
    @State private var taps = 0

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .onTapGesture { open() }
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }

    private func open() {
        taps += 1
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

/// How far a folder has opened after zooming out of its cover. Its cover
/// recipes start in the mosaic, fly to their own places, then settle into
/// the page.
enum RecipeGatherPhase {
    case gathered
    case scattering
    case settled
}

/// Tells a folder's recipes which of them are in flight while it opens.
struct RecipeGathering {
    let flyingIDs: [Recipe.ID]
    let phase: RecipeGatherPhase

    /// Titles and the recipes not on the cover wait until the flight starts.
    var hidesSurroundings: Bool { phase == .gathered }

    /// A flying cover's own copy stays hidden until its flight lands.
    func hidesCover(of id: Recipe.ID) -> Bool {
        phase != .settled && flyingIDs.contains(id)
    }

    func isFlying(_ id: Recipe.ID) -> Bool {
        flyingIDs.contains(id)
    }
}

extension EnvironmentValues {
    @Entry var recipeGathering: RecipeGathering? = nil
}

/// Where each flying cover should land.
struct RecipeCoverAnchorsKey: PreferenceKey {
    static let defaultValue: [Recipe.ID: Anchor<CGRect>] = [:]

    static func reduce(
        value: inout [Recipe.ID: Anchor<CGRect>],
        nextValue: () -> [Recipe.ID: Anchor<CGRect>]
    ) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Reports this cover as a landing spot while its folder opens, and keeps
    /// it hidden until the flying copy lands on it.
    func gatherLanding(_ id: Recipe.ID, in gathering: RecipeGathering?) -> some View {
        anchorPreference(key: RecipeCoverAnchorsKey.self, value: .bounds) { anchor in
            gathering?.isFlying(id) == true ? [id: anchor] : [:]
        }
        .opacity(gathering?.hidesCover(of: id) == true ? 0 : 1)
    }
}
