import SwiftUI

/// What the cook can do with a recipe, in one row above its title. Icon
/// actions like Save sit on the left; Cook sits on the right.
struct RecipeActionRow: View {
    enum Cook: Equatable {
        /// The steps are still loading: a skeleton holds Cook's place.
        case loading
        case ready(isCooking: Bool)
        /// No steps to cook.
        case unavailable
    }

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

            switch cook {
            case .loading:
                Capsule()
                    .fill(UniColor.surfaceWarm)
                    .frame(width: 92, height: UniActionButton.Size.small.height)
                    .accessibilityHidden(true)
            case let .ready(isCooking):
                UniActionButton(
                    title: isCooking ? "Resume" : "Cook",
                    systemImage: "play.fill",
                    size: .small,
                    action: startCooking
                )
                .accessibilityHint(isCooking ? "Goes back to cook mode" : "Steps through the instructions one at a time")
                .accessibilityIdentifier("recipe-cook")
            case .unavailable:
                EmptyView()
            }
        }
    }
}
