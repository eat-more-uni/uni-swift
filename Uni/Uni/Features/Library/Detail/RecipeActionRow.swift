import SwiftUI

/// What the cook can do with a recipe, in one row above its title. The
/// main action leads on the left; icon actions gather on the right.
struct RecipeActionRow: View {
    let isSaved: Bool
    let save: () -> Void

    var body: some View {
        HStack(spacing: UniSpace.s2) {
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
