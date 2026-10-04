import Foundation
import Observation
import UserNotifications

/// Countdowns started from recipe steps. They outlive the recipe page, and
/// each schedules a notification so it can still alert with the app closed.
@MainActor
@Observable
final class RecipeTimers: TimerLauncher {
    struct Running: Identifiable, Equatable {
        let id: String
        /// How long it was set for, like "10 minutes".
        let label: String
        /// The step it came from.
        let context: String
        let endsAt: Date
    }

    /// Oldest first.
    private(set) var running: [Running] = []

    private let now: () -> Date
    private let schedule: (_ id: String, _ title: String, _ body: String, _ seconds: TimeInterval) -> Void
    private let cancelAlert: (String) -> Void

    init(
        now: @escaping () -> Date = Date.init,
        schedule: @escaping (_ id: String, _ title: String, _ body: String, _ seconds: TimeInterval) -> Void
            = RecipeTimers.scheduleNotification,
        cancel: @escaping (String) -> Void = RecipeTimers.cancelNotification
    ) {
        self.now = now
        self.schedule = schedule
        cancelAlert = cancel
    }

    func launch(seconds: Int, context: String) {
        start(id: UUID().uuidString, seconds: seconds, context: context)
    }

    func start(id: String, seconds: Int, context: String) {
        let label = DurationText.format(TimerDuration(minimumSeconds: seconds, maximumSeconds: seconds))
        running.removeAll { $0.id == id }
        running.append(Running(
            id: id,
            label: label,
            context: context,
            endsAt: now().addingTimeInterval(TimeInterval(seconds))
        ))
        schedule(id, "\(label) timer done", context, TimeInterval(seconds))
    }

    func cancel(id: String) {
        running.removeAll { $0.id == id }
        cancelAlert(id)
    }

    /// Whole seconds left, zero once it has run out, or nil if not running.
    func remaining(for id: String) -> Int? {
        guard let timer = running.first(where: { $0.id == id }) else { return nil }
        return max(0, Int(timer.endsAt.timeIntervalSince(now()).rounded(.up)))
    }

    nonisolated private static func scheduleNotification(id: String, title: String, body: String, seconds: TimeInterval) {
        let center = UNUserNotificationCenter.current()
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    nonisolated private static func cancelNotification(id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}

extension RecipeTimers {
    /// "5:00", or "1:05:00" past an hour.
    nonisolated static func clock(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        let remainder = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
            : String(format: "%d:%02d", minutes, remainder)
    }
}
