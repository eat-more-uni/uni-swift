import Foundation

/// A countdown started from a recipe step in cook mode. It's done once no
/// time is left; pausing holds what's left until it resumes.
nonisolated struct CookTimer: Identifiable, Equatable {
    enum State: Equatable {
        case running(endsAt: Date)
        case paused(remaining: TimeInterval)
    }

    let id: UUID
    /// The step it was started from.
    let stepID: UUID
    /// How long it was set for, like "10 minutes".
    let label: String
    let duration: TimeInterval
    private(set) var state: State

    init(id: UUID = UUID(), stepID: UUID, duration: TimeInterval, startedAt now: Date) {
        self.id = id
        self.stepID = stepID
        self.duration = duration
        label = DurationText.format(TimerDuration(minimumSeconds: Int(duration), maximumSeconds: Int(duration)))
        state = .running(endsAt: now.addingTimeInterval(duration))
    }

    func remaining(at now: Date) -> TimeInterval {
        switch state {
        case let .running(endsAt): max(0, endsAt.timeIntervalSince(now))
        case let .paused(remaining): remaining
        }
    }

    func isDone(at now: Date) -> Bool {
        remaining(at: now) <= 0
    }

    var isPaused: Bool {
        if case .paused = state { true } else { false }
    }

    /// When a running timer ends, for views that count down on their own.
    var endsAt: Date? {
        if case let .running(endsAt) = state { endsAt } else { nil }
    }

    mutating func pause(at now: Date) {
        guard case .running = state else { return }
        state = .paused(remaining: remaining(at: now))
    }

    mutating func resume(at now: Date) {
        guard case let .paused(remaining) = state else { return }
        state = .running(endsAt: now.addingTimeInterval(remaining))
    }
}
