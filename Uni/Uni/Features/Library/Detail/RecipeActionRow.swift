import SwiftUI

/// What the cook can do with a recipe, in one row above its title. The
/// main action leads on the left; icon actions gather on the right.
struct RecipeActionRow: View {
    let isSaved: Bool
    /// Nil hides Cook, as while the steps load or when there are none.
    let cook: (() -> Void)?
    let save: () -> Void

    var body: some View {
        HStack(spacing: UniSpace.s2) {
            if let cook {
                UniActionButton(title: "Cook", systemImage: "play.fill", action: cook)
                    .accessibilityHint("Steps through the instructions one at a time")
                    .accessibilityIdentifier("recipe-cook")
            }
            Spacer(minLength: 0)
            UniToggleIconButton(
                title: "Save",
                onTitle: "Saved",
                systemImage: "bookmark",
                isOn: isSaved,
                action: save
            )
            .accessibilityIdentifier("recipe-save")
        }
    }
}
