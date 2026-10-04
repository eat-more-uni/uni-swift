import Foundation
import Testing
@testable import Uni

private let recipeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let userID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
private let butterID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!
private let butterNoteID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
private let restID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!
private let bakeID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A3")!

private let stepText = "Melt the butter, rest 10 minutes, bake 20-25 minutes."

private let butterNote = #"{"id":"\#(butterNoteID)","kind":"ingredient","origin":"manual","start_utf16":9,"length_utf16":6,"surface_text":"butter","ingredient_id":"\#(butterID)"}"#
private let restTimer = #"{"id":"\#(restID)","kind":"timer","origin":"manual","start_utf16":22,"length_utf16":10,"surface_text":"10 minutes","minimum_seconds":600,"maximum_seconds":600}"#
private let bakeTimer = #"{"id":"\#(bakeID)","kind":"timer","origin":"automatic","start_utf16":39,"length_utf16":13,"surface_text":"20-25 minutes","minimum_seconds":1200,"maximum_seconds":1500}"#

private func step(_ annotations: [String] = [butterNote, restTimer, bakeTimer], text: String = stepText) throws -> Instruction {
    try JSONDecoder().decode(Instruction.self, from: Data(
        #"{"id":"00000000-0000-0000-0000-0000000000E1","recipe_id":"\#(recipeID)","user_id":"\#(userID)","position":0,"text":"\#(text)","annotations":[\#(annotations.joined(separator: ","))]}"#.utf8
    ))
}

private let butter = Ingredient(
    id: butterID, recipeID: recipeID, userID: userID, position: 0,
    text: "unsalted butter", quantity: "2", unit: "tbsp", imagePath: nil
)

@MainActor
private final class RecordingTimerLauncher: TimerLauncher {
    var launches: [(seconds: Int, context: String)] = []

    func launch(seconds: Int, context: String) {
        launches.append((seconds, context))
    }
}

@MainActor
struct ChipActionTests {
    @Test func ingredient_chip_shows_the_linked_ingredient_and_amount() throws {
        let action = ChipAction(chipID: butterNoteID, in: try step(), ingredients: [butter])

        #expect(action == .showIngredient(IngredientCard(id: butterNoteID, name: "unsalted butter", amount: "2 tbsp")))
    }

    @Test func fixed_timer_starts_with_its_duration_and_step() throws {
        let action = ChipAction(chipID: restID, in: try step(), ingredients: [butter])

        #expect(action == .startTimer(seconds: 600, context: stepText))
    }

    @Test func range_timer_starts_at_its_maximum() throws {
        guard case let .adjustTimer(adjustment) = ChipAction(chipID: bakeID, in: try step(), ingredients: [butter]) else {
            Issue.record("expected an adjustable timer")
            return
        }

        #expect(adjustment.range == 1200...1500)
        #expect(adjustment.seconds == 1500)
        #expect(adjustment.step == 60)
    }

    @Test func adjusted_range_sends_the_chosen_length() throws {
        guard case var .adjustTimer(adjustment) = ChipAction(chipID: bakeID, in: try step(), ingredients: [butter]) else {
            Issue.record("expected an adjustable timer")
            return
        }
        let launcher = RecordingTimerLauncher()

        adjustment.seconds = 1320
        adjustment.start(on: launcher)

        #expect(launcher.launches.map(\.seconds) == [1320])
        #expect(launcher.launches.map(\.context) == [stepText])
    }

    @Test func chip_for_a_deleted_ingredient_does_nothing() throws {
        #expect(ChipAction(chipID: butterNoteID, in: try step(), ingredients: []) == nil)
    }

    @Test func malformed_annotation_falls_back_to_plain_text() throws {
        let broken = #"{"id":"\#(restID)","kind":"timer","origin":"manual","start_utf16":22,"length_utf16":10,"surface_text":"10 minutes","minimum_seconds":"soon"}"#

        let spans = try step([butterNote, broken]).chipSpans(ingredients: [butter])

        #expect(spans.map(\.chip.id) == [butterNoteID])
    }

    @Test func stale_annotation_falls_back_to_plain_text() throws {
        let spans = try step(text: "Melt the margarine, rest 10 minutes, bake 20-25 minutes.").chipSpans(ingredients: [butter])

        #expect(!spans.map(\.chip.id).contains(butterNoteID))
    }

    @Test func voiceover_hears_an_ingredient_chips_amount() throws {
        let spans = try step().chipSpans(ingredients: [butter])

        #expect(spans.first?.chip.accessibilityLabel == "butter, ingredient, 2 tbsp")
    }
}
