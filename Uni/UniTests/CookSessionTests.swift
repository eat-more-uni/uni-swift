import Foundation
import Testing
@testable import Uni

private let recipeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let userID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

private func recipe(steps count: Int, id: UUID = recipeID, title: String = "Bread") throws -> Recipe {
    let steps = (0..<count).map { index in
        #"{"id":"\#(UUID())","recipe_id":"\#(id)","user_id":"\#(userID)","position":\#(index),"text":"Step text \#(index)","annotations":[]}"#
    }
    return try JSONDecoder().decode(Recipe.self, from: Data(
        #"{"id":"\#(id)","user_id":"\#(userID)","title":"\#(title)","source_url":null,"source_name":null,"notes":null,"cover_path":null,"status":"published","version":1,"created_at":"2026-09-13T00:00:00Z","updated_at":"2026-09-13T00:00:00Z","ingredients":[],"instructions":[\#(steps.joined(separator: ","))],"recipe_folders":[]}"#.utf8
    ))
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

    func cancelAll() { log.append("cancelAll") }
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
        let session = CookSession(recipe: try recipe(steps: 4), alerts: RecordingAlerts())

        #expect(session.progress == 0.25)
        session.move(to: 3)
        #expect(session.progress == 1)
        session.move(to: 9)
        #expect(session.activeIndex == 3)
    }

    @Test func opens_at_the_step_it_was_started_from() throws {
        let session = CookSession(recipe: try recipe(steps: 4), startingAt: 2, alerts: RecordingAlerts())

        #expect(session.activeIndex == 2)
    }

    @Test func starting_a_timer_schedules_its_alert() async throws {
        let alerts = RecordingAlerts()
        let cooking = try recipe(steps: 3)
        let steps = cooking.instructions
        let session = CookSession(recipe: cooking, alerts: alerts)

        let timer = try #require(await session.startTimer(seconds: 600, for: steps[1].id))

        #expect(alerts.scheduled == [TimerAlert(id: timer.id, seconds: 600, title: "Step 2: 10 minutes is up", body: "Bread")])
        #expect(session.silentTimerIDs.isEmpty)
    }

    @Test func declined_alerts_leave_the_timer_running_silently() async throws {
        let alerts = RecordingAlerts()
        alerts.allowed = false
        let cooking = try recipe(steps: 1)
        let steps = cooking.instructions
        let session = CookSession(recipe: cooking, alerts: alerts)

        let timer = try #require(await session.startTimer(seconds: 60, for: steps[0].id))

        #expect(session.timers.map(\.id) == [timer.id])
        #expect(session.silentTimerIDs == [timer.id])
    }

    @Test func resuming_reschedules_the_alert_for_the_time_left() async throws {
        let alerts = RecordingAlerts()
        let clock = Clock()
        let cooking = try recipe(steps: 1)
        let steps = cooking.instructions
        let session = CookSession(recipe: cooking, alerts: alerts, now: { clock.now })
        let timer = try #require(await session.startTimer(seconds: 300, for: steps[0].id))

        clock.now += 100
        session.pause(timer.id)
        clock.now += 1_000
        await session.resume(timer.id)

        #expect(alerts.log == ["start", "pause", "resume"])
        #expect(alerts.scheduled.last?.seconds == 200)
    }

    @Test func timers_from_other_steps_stay_in_view() async throws {
        let cooking = try recipe(steps: 3)
        let steps = cooking.instructions
        let session = CookSession(recipe: cooking, alerts: RecordingAlerts())
        let early = try #require(await session.startTimer(seconds: 60, for: steps[0].id))
        let here = try #require(await session.startTimer(seconds: 60, for: steps[2].id))

        session.move(to: 2)

        #expect(session.timers(for: steps[2].id).map(\.id) == [here.id])
        #expect(session.timers(otherThan: steps[2].id).map(\.id) == [early.id])
    }

    @Test func a_session_runs_at_most_six_timers() async throws {
        let alerts = RecordingAlerts()
        let cooking = try recipe(steps: 1)
        let session = CookSession(recipe: cooking, alerts: alerts)
        for _ in 0..<CookSession.timerLimit {
            await session.startTimer(seconds: 60, for: cooking.instructions[0].id)
        }

        let extra = await session.startTimer(seconds: 60, for: cooking.instructions[0].id)

        #expect(extra == nil)
        #expect(session.timers.count == 6)
        #expect(alerts.scheduled.count == 6)
    }

    @Test func ending_cook_mode_cancels_every_alert() async throws {
        let alerts = RecordingAlerts()
        let cooking = try recipe(steps: 2)
        let steps = cooking.instructions
        let session = CookSession(recipe: cooking, alerts: alerts)
        await session.startTimer(seconds: 60, for: steps[0].id)
        await session.startTimer(seconds: 60, for: steps[1].id)

        session.end()

        #expect(session.timers.isEmpty)
        #expect(alerts.log.filter { $0 == "cancel" }.count == 2)
    }
}

@MainActor
struct CookModeTests {
    @Test func opening_clears_alerts_left_from_a_previous_launch() {
        let alerts = RecordingAlerts()

        _ = CookMode(alerts: alerts)

        #expect(alerts.log == ["cancelAll"])
    }

    @Test func leaving_keeps_the_session_and_its_timers() async throws {
        let bread = try recipe(steps: 3)
        let cookMode = CookMode(alerts: RecordingAlerts())
        cookMode.open(bread, at: CookStart(stepIndex: 1))
        await cookMode.session?.startTimer(seconds: 60, for: bread.instructions[1].id)

        cookMode.leave()
        cookMode.open(bread)

        #expect(cookMode.isPresented)
        #expect(cookMode.session?.activeIndex == 1)
        #expect(cookMode.session?.timers.count == 1)
    }

    @Test func cooking_another_recipe_replaces_the_session() async throws {
        let bread = try recipe(steps: 2)
        let soup = try recipe(steps: 2, id: UUID(), title: "Soup")
        let alerts = RecordingAlerts()
        let cookMode = CookMode(alerts: alerts)
        cookMode.open(bread)
        await cookMode.session?.startTimer(seconds: 60, for: bread.instructions[0].id)

        #expect(cookMode.recipeWithTimers(otherThan: soup.id) == "Bread")
        cookMode.open(soup)

        #expect(cookMode.session?.recipeTitle == "Soup")
        #expect(alerts.log.last == "cancel")
    }

    @Test func ending_early_stops_the_session_without_leaving_the_recipe() async throws {
        let bread = try recipe(steps: 2)
        let alerts = RecordingAlerts()
        let cookMode = CookMode(alerts: alerts)
        cookMode.open(bread)
        await cookMode.session?.startTimer(seconds: 60, for: bread.instructions[0].id)

        cookMode.end()

        #expect(cookMode.session == nil)
        #expect(!cookMode.isPresented)
        #expect(cookMode.finishedRecipeID == nil)
        #expect(alerts.log.last == "cancel")
    }

    @Test func finishing_ends_the_session() throws {
        let bread = try recipe(steps: 2)
        let cookMode = CookMode(alerts: RecordingAlerts())
        cookMode.open(bread)

        cookMode.finish()

        #expect(cookMode.session == nil)
        #expect(!cookMode.isPresented)
        #expect(cookMode.finishedRecipeID == bread.id)
    }
}

struct CookStepStopsTests {
    private let stops = CookStepStops(stops: [0, 200, 450, 700], current: 1)

    @Test func settles_on_the_nearest_stop() {
        #expect(stops.stop(nearest: 230) == 200)
        #expect(stops.stop(nearest: 360) == 450)
    }

    @Test func a_long_step_scrolls_freely_until_it_ends() {
        let long = CookStepStops(ranges: [0...0, 200...900, 1_000...1_000], current: 1)

        #expect(long.stop(nearest: 540) == 540)
        #expect(long.stop(nearest: 960) == 1_000)
        #expect(long.step(at: 700) == 1)
    }

    @Test func scrolling_up_into_a_long_step_lands_at_its_bottom() {
        let long = CookStepStops(ranges: [0...0, 200...900, 1_000...1_000], current: 2)

        #expect(long.stop(nearest: 930) == 900)
    }

    @Test func a_jump_reaches_any_step() {
        #expect(stops.stop(nearest: 700, isFling: false) == 700)
    }

    @Test func a_hard_fling_moves_one_step_at_most() {
        #expect(stops.stop(nearest: 900) == 450)
        #expect(stops.stop(nearest: -300) == 0)
    }
}
