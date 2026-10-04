import Foundation
import Testing
@testable import Uni

@MainActor
struct RecipeTimersTests {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_000)
    }

    private struct Alert: Equatable {
        let id: String
        let title: String
        let body: String
        let seconds: TimeInterval
    }

    private func timers(
        _ clock: Clock,
        scheduled: @escaping (Alert) -> Void = { _ in },
        cancelled: @escaping (String) -> Void = { _ in }
    ) -> RecipeTimers {
        RecipeTimers(
            now: { clock.now },
            schedule: { scheduled(Alert(id: $0, title: $1, body: $2, seconds: $3)) },
            cancel: cancelled
        )
    }

    @Test func started_timer_counts_down() {
        let clock = Clock()
        let store = timers(clock)
        store.start(id: "rest", seconds: 300, context: "Rest the dough.")

        clock.now += 60

        #expect(store.remaining(for: "rest") == 240)
    }

    @Test func timer_that_ran_out_reads_zero() {
        let clock = Clock()
        let store = timers(clock)
        store.start(id: "rest", seconds: 30, context: "Rest the dough.")

        clock.now += 90

        #expect(store.remaining(for: "rest") == 0)
    }

    @Test func starting_a_timer_schedules_its_alert() {
        var alerts: [Alert] = []
        let store = timers(Clock(), scheduled: { alerts.append($0) })

        store.start(id: "rest", seconds: 600, context: "Rest the dough.")

        #expect(alerts == [Alert(id: "rest", title: "10 minutes timer done", body: "Rest the dough.", seconds: 600)])
    }

    @Test func cancelling_stops_the_timer_and_its_alert() {
        var cancelled: [String] = []
        let store = timers(Clock(), cancelled: { cancelled.append($0) })
        store.start(id: "rest", seconds: 300, context: "Rest the dough.")

        store.cancel(id: "rest")

        #expect(store.remaining(for: "rest") == nil)
        #expect(cancelled == ["rest"])
    }

    @Test func timer_that_never_started_has_no_time_left() {
        #expect(timers(Clock()).remaining(for: "rest") == nil)
    }

    @Test func launching_from_a_chip_starts_a_new_timer_each_time() {
        let store = timers(Clock())

        store.launch(seconds: 600, context: "Bake.")
        store.launch(seconds: 600, context: "Bake.")

        #expect(store.running.map(\.label) == ["10 minutes", "10 minutes"])
        #expect(Set(store.running.map(\.id)).count == 2)
    }

    @Test func clock_reads_minutes_then_hours() {
        #expect(RecipeTimers.clock(300) == "5:00")
        #expect(RecipeTimers.clock(3900) == "1:05:00")
    }
}
