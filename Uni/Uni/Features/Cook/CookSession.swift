import Foundation
import Observation

/// One cook's pass through a recipe: the step in focus and the timers they've
/// started. Every timer also has a system alert, so it sounds with the app
/// closed.
@MainActor
@Observable
final class CookSession {
    let recipeID: Recipe.ID
    let recipeTitle: String
    let steps: [Instruction]
    let ingredients: [Ingredient]
    let coverPath: String?
    /// The cover version the recipe page showed, so the finish screen draws
    /// the same image from cache.
    let coverRefreshID: UUID
    let startedAt: Date
    private(set) var activeIndex: Int
    /// Oldest first.
    private(set) var timers: [CookTimer] = []
    /// Timers whose alert couldn't be scheduled, because the cook declined
    /// alerts. They still count down in the app.
    private(set) var silentTimerIDs: Set<UUID> = []

    @ObservationIgnored private let alerts: any TimerAlerts
    @ObservationIgnored private let now: () -> Date

    init(
        recipe: Recipe,
        startingAt index: Int = 0,
        coverRefreshID: UUID = UUID(),
        alerts: (any TimerAlerts)? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        recipeID = recipe.id
        recipeTitle = recipe.displayTitle
        steps = recipe.instructions
        ingredients = recipe.ingredients
        coverPath = recipe.coverPath
        self.coverRefreshID = coverRefreshID
        startedAt = now()
        activeIndex = min(max(0, index), max(0, steps.count - 1))
        self.alerts = alerts ?? SystemTimerAlerts()
        self.now = now
    }

    var activeStep: Instruction? {
        steps.indices.contains(activeIndex) ? steps[activeIndex] : nil
    }

    /// How far through the steps the cook is, from just started to the last.
    var progress: Double {
        steps.isEmpty ? 0 : Double(activeIndex + 1) / Double(steps.count)
    }

    /// The most timers a session runs at once, finished ones included until
    /// they're dismissed.
    static let timerLimit = 10

    var canStartTimer: Bool {
        timers.count < Self.timerLimit
    }

    func timers(for stepID: UUID) -> [CookTimer] {
        timers.filter { $0.stepID == stepID }
    }

    /// Timers started from any step but `stepID`, so none drops out of sight
    /// when the cook moves on.
    func timers(otherThan stepID: UUID?) -> [CookTimer] {
        timers.filter { $0.stepID != stepID }
    }

    func stepNumber(of stepID: UUID) -> Int? {
        steps.firstIndex { $0.id == stepID }.map { $0 + 1 }
    }

    func move(to index: Int) {
        activeIndex = min(max(0, index), max(0, steps.count - 1))
    }

    func focus(on stepID: UUID) {
        if let index = steps.firstIndex(where: { $0.id == stepID }) { activeIndex = index }
    }

    /// Nil when the session already has its limit of timers.
    @discardableResult
    func startTimer(seconds: Int, for stepID: UUID) async -> CookTimer? {
        guard canStartTimer else { return nil }
        let timer = CookTimer(stepID: stepID, duration: TimeInterval(seconds), startedAt: now())
        timers.append(timer)
        await scheduleAlert(for: timer, in: timer.duration)
        return timer
    }

    func pause(_ id: UUID) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[index].pause(at: now())
        alerts.pause(id: id)
    }

    func resume(_ id: UUID) async {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[index].resume(at: now())
        let timer = timers[index]
        await scheduleAlert(for: timer, in: timer.remaining(at: now()), resuming: true)
    }

    /// Stops a timer, or dismisses one that has finished.
    func cancel(_ id: UUID) {
        timers.removeAll { $0.id == id }
        silentTimerIDs.remove(id)
        alerts.cancel(id: id)
    }

    /// Ending the session stops its timers.
    func end() {
        for timer in timers { alerts.cancel(id: timer.id) }
        timers.removeAll()
        silentTimerIDs.removeAll()
    }

    private func scheduleAlert(for timer: CookTimer, in seconds: TimeInterval, resuming: Bool = false) async {
        let step = stepNumber(of: timer.stepID).map { "Step \($0)" } ?? "Timer"
        let alert = TimerAlert(
            id: timer.id,
            seconds: seconds,
            title: "\(step): \(timer.label) is up",
            body: recipeTitle
        )
        let scheduled = resuming ? await alerts.resume(alert) : await alerts.start(alert)
        if scheduled {
            silentTimerIDs.remove(timer.id)
        } else {
            silentTimerIDs.insert(timer.id)
        }
    }
}

extension CookSession {
    /// The timer most worth glancing at: one that's up, else the one ending
    /// soonest, else a paused one.
    func soonestTimer(at now: Date) -> CookTimer? {
        timers.first { $0.isDone(at: now) }
            ?? timers.filter { !$0.isPaused }.min { $0.remaining(at: now) < $1.remaining(at: now) }
            ?? timers.first
    }

    /// The soonest timer as the dock's play button shows it.
    func dockTimer(at now: Date) -> UniDockPlayButton.Timer? {
        guard let timer = soonestTimer(at: now) else { return nil }
        if timer.isDone(at: now) { return .done }
        if let endsAt = timer.endsAt { return .running(endsAt: endsAt, duration: timer.duration) }
        return .paused(fraction: timer.duration > 0 ? timer.remaining(at: now) / timer.duration : 0)
    }
}
