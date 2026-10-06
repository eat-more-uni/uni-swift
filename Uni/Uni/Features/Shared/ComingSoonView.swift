import SwiftUI

/// Placeholder for a feature the backend cannot honestly support yet.
///
/// One sentence naming what the page will do, and nothing tappable — a screen
/// that says one true thing beats one that pretends.
struct ComingSoonView: View {
    let title: String
    let systemImage: String
    let goal: String

    var body: some View {
        UniScreen(
            title,
            swipesBetweenTabs: true,
            empty: UniEmptyState(
                title: "Coming soon",
                message: goal,
                systemImage: systemImage,
                // A placeholder, so it shares the screen with the dock's mascot.
                mascot: .init(activity: .thinking, takesStage: false)
            )
        ) {
            EmptyView()
        }
    }
}
