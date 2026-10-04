import Foundation
import Testing
@testable import Uni

private let recipeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let userID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

private func steps(_ count: Int) throws -> [Instruction] {
    try (0..<count).map { index in
        try JSONDecoder().decode(Instruction.self, from: Data(
            #"{"id":"\#(UUID())","recipe_id":"\#(recipeID)","user_id":"\#(userID)","position":\#(index),"text":"Step text \#(index)","annotations":[]}"#.utf8
        ))
    }
}

@MainActor
private final class Clock {
    var now = Date(timeIntervalSince1970: 1_000)
}

@MainActor
private final class RecordingAlerts: TimerAlerts {
    var allowed = true
    var log: [String] = []
    var scheduled: [TimerAlert] = []

    func start(_ alert: TimerAlert) async -> Bool {
        log.append("start")
        scheduled.append(alert)
        return allowed
    }

    func pause(id: UUID) { log.append("pause") }

    func resume(_ alert: TimerAlert) async -> Bool {
        log.append("resume")
        scheduled.append(alert)
        return allowed
    }

    func cancel(id: UUID) { log.append("cancel") }
}

struct CookTimerTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func running_timer_counts_down_to_done() {
        let timer = CookTimer(stepID: UUID(), duration: 300, startedAt: start)

        #expect(timer.remaining(at: start + 60) == 240)
        #expect(!timer.isDone(at: start + 299))
        #expect(timer.isDone(at: start + 400))
        #expect(timer.remaining(at: start + 400) == 0)
    }

    @Test func paused_timer_holds_its_time() {
        var timer = CookTimer(stepID: UUID(), duration: 300, startedAt: start)

        timer.pause(at: start + 100)

        #expect(timer.isPaused)
        #expect(timer.remaining(at: start + 1_000) == 200)
        #expect(timer.endsAt == nil)
    }

    @Test func resumed_timer_ends_later_by_the_pause() {
        var timer = CookTimer(stepID: UUID(), duration: 300, startedAt: start)
        timer.pause(at: start + 100)

        timer.resume(at: start + 500)

        #expect(timer.endsAt == start + 700)
        #expect(timer.remaining(at: start + 600) == 100)
    }

    @Test func timer_reads_its_length() {
        #expect(CookTimer(stepID: UUID(), duration: 1500, startedAt: start).label == "25 minutes")
    }
}

@MainActor
struct CookSessionTests {
    @Test func progress_follows_the_active_step() throws {
        let session = CookSession(recipeTitle: "Bread", steps: try steps(4), alerts: RecordingAlerts())

        #expect(session.progress == 0.25)
        session.move(to: 3)
        #expect(session.progress == 1)
        session.move(to: 9)
        #expect(session.activeIndex == 3)
    }

    @Test func opens_at_the_step_it_was_started_from() throws {
        let session = CookSession(recipeTitle: "Bread", steps: try steps(4), startingAt: 2, alerts: RecordingAlerts())

        #expect(session.activeIndex == 2)
    }

    @Test func starting_a_timer_schedules_its_alert() async throws {
        let alerts = RecordingAlerts()
        let steps = try steps(3)
        let session = CookSession(recipeTitle: "Bread", steps: steps, alerts: alerts)

        let timer = await session.startTimer(seconds: 600, for: steps[1].id)

        #expect(alerts.scheduled == [TimerAlert(id: timer.id, seconds: 600, title: "Step 2: 10 minutes is up", body: "Bread")])
        #expect(session.silentTimerIDs.isEmpty)
    }

    @Test func declined_alerts_leave_the_timer_running_silently() async throws {
        let alerts = RecordingAlerts()
        alerts.allowed = false
        let steps = try steps(1)
        let session = CookSession(recipeTitle: "Bread", steps: steps, alerts: alerts)

        let timer = await session.startTimer(seconds: 60, for: steps[0].id)

        #expect(session.timers.map(\.id) == [timer.id])
        #expect(session.silentTimerIDs == [timer.id])
    }

    @Test func resuming_reschedules_the_alert_for_the_time_left() async throws {
        let alerts = RecordingAlerts()
        let clock = Clock()
        let steps = try steps(1)
        let session = CookSession(recipeTitle: "Bread", steps: steps, alerts: alerts, now: { clock.now })
        let timer = await session.startTimer(seconds: 300, for: steps[0].id)

        clock.now += 100
        session.pause(timer.id)
        clock.now += 1_000
        await session.resume(timer.id)

        #expect(alerts.log == ["start", "pause", "resume"])
        #expect(alerts.scheduled.last?.seconds == 200)
    }

    @Test func timers_from_other_steps_stay_in_view() async throws {
        let steps = try steps(3)
        let session = CookSession(recipeTitle: "Bread", steps: steps, alerts: RecordingAlerts())
        let early = await session.startTimer(seconds: 60, for: steps[0].id)
        let here = await session.startTimer(seconds: 60, for: steps[2].id)

        session.move(to: 2)

        #expect(session.timers(for: steps[2].id).map(\.id) == [here.id])
        #expect(session.timers(otherThan: steps[2].id).map(\.id) == [early.id])
    }

    @Test func ending_cook_mode_cancels_every_alert() async throws {
        let alerts = RecordingAlerts()
        let steps = try steps(2)
        let session = CookSession(recipeTitle: "Bread", steps: steps, alerts: alerts)
        await session.startTimer(seconds: 60, for: steps[0].id)
        await session.startTimer(seconds: 60, for: steps[1].id)

        session.end()

        #expect(session.timers.isEmpty)
        #expect(alerts.log.filter { $0 == "cancel" }.count == 2)
    }
}
