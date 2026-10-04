import Foundation
import Observation

/// Where cook mode opens, and a timer to start there.
struct CookStart: Equatable {
    let stepIndex: Int
    var timerSeconds: Int?
}

/// The one cook mode the app has. Leaving it keeps the session, so the cook
/// can come back to the same step with the timers where they were. Cooking
/// another recipe replaces it.
@MainActor
@Observable
final class CookMode {
    private(set) var session: CookSession?
    var isPresented = false
    /// The recipe last finished, so its page can step back to the gallery.
    private(set) var finishedRecipeID: Recipe.ID?

    @ObservationIgnored private let alerts: any TimerAlerts

    init(alerts: (any TimerAlerts)? = nil) {
        let alerts = alerts ?? SystemTimerAlerts()
        self.alerts = alerts
        // Sessions don't outlive the app, so any alert still scheduled
        // belongs to a timer that's gone.
        alerts.cancelAll()
    }

    func isCooking(_ recipeID: Recipe.ID) -> Bool {
        session?.recipeID == recipeID
    }

    /// The other recipe whose running timers cooking `recipeID` would stop.
    func recipeWithTimers(otherThan recipeID: Recipe.ID) -> String? {
        guard let session, session.recipeID != recipeID, !session.timers.isEmpty else { return nil }
        return session.recipeTitle
    }

    /// Opens cook mode for `recipe` at a step, resuming its session if it
    /// has one, and starts a timer there if one is asked for.
    func open(_ recipe: Recipe, at start: CookStart? = nil, coverRefreshID: UUID = UUID()) {
        let stepIndex = start?.stepIndex
        let timerSeconds = start?.timerSeconds
        if session?.recipeID != recipe.id {
            session?.end()
            session = CookSession(recipe: recipe, startingAt: stepIndex ?? 0, coverRefreshID: coverRefreshID, alerts: alerts)
        } else if let stepIndex {
            session?.move(to: stepIndex)
        }
        finishedRecipeID = nil
        isPresented = true
        guard let timerSeconds, let session, let step = session.activeStep else { return }
        Task { await session.startTimer(seconds: timerSeconds, for: step.id) }
    }

    /// Shows the session in progress again.
    func resume() {
        guard session != nil else { return }
        isPresented = true
    }

    /// Hides cook mode; its session and timers carry on.
    func leave() {
        isPresented = false
    }

    /// Ends the session early, stopping its timers, and leaves the recipe
    /// page where it is.
    func end() {
        session?.end()
        session = nil
        isPresented = false
    }

    /// Ends the session after its last step.
    func finish() {
        finishedRecipeID = session?.recipeID
        session?.end()
        session = nil
        isPresented = false
    }
}
