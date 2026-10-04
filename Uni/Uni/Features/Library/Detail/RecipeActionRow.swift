import SwiftUI

/// What the cook can do with a recipe, in one row above its title. Icon
/// actions like Save sit on the left; Cook sits on the right.
struct RecipeActionRow: View {
    enum Cook: Equatable {
        /// Still working out whether it reads Cook or Resume: a play circle.
        case pending
        case ready(isCooking: Bool)
        /// No steps to cook.
        case unavailable
    }

    @State private var isRevealed = false

    let isSaved: Bool
    let cook: Cook
    let startCooking: () -> Void
    let save: () -> Void

    var body: some View {
        HStack(spacing: UniSpace.s2) {
            UniToggleIconButton(
                title: "Save",
                onTitle: "Saved",
                systemImage: "bookmark",
                isOn: isSaved,
                iconSize: 20,
                side: 38,
                action: save
            )
            .padding(.leading, -UniSpace.s2)
            .accessibilityIdentifier("recipe-save")

            Spacer(minLength: 0)

            if cook != .unavailable {
                UniActionButton(
                    title: isCooking ? "Resume" : "Cook",
                    systemImage: "play.fill",
                    size: .small,
                    isExpanded: cook != .pending && isRevealed,
                    action: { if cook != .pending { startCooking() } }
                )
                .accessibilityHint(isCooking ? "Goes back to cook mode" : "Steps through the instructions one at a time")
                .accessibilityIdentifier("recipe-cook")
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.74), value: cook)
        // Grows a beat after it settles, so the grow plays on screen even when
        // the page appears already knowing the label.
        .task(id: cook == .pending) {
            guard cook != .pending, !isRevealed else { return }
            try? await Task.sleep(for: .milliseconds(180))
            isRevealed = true
        }
    }

    private var isCooking: Bool {
        cook == .ready(isCooking: true)
    }
}
