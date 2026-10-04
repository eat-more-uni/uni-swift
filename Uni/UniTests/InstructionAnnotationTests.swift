import Foundation
import Testing
@testable import Uni

private let flourID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!
private let saltID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F2")!
private let flourNoteID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
private let restTimerID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!
private let saltNoteID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A3")!

private let mixText = "Mix flour and salt, rest 10-15 minutes."

private let flourNote = #"{"id":"00000000-0000-0000-0000-0000000000A1","kind":"ingredient","origin":"manual","start_utf16":4,"length_utf16":5,"surface_text":"flour","ingredient_id":"00000000-0000-0000-0000-0000000000F1","minimum_seconds":null,"maximum_seconds":null,"instruction_id":"00000000-0000-0000-0000-0000000000E1","recipe_id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002"}"#
private let saltNote = #"{"id":"00000000-0000-0000-0000-0000000000A3","kind":"ingredient","origin":"automatic","start_utf16":14,"length_utf16":4,"surface_text":"salt","ingredient_id":"00000000-0000-0000-0000-0000000000F2"}"#
private let restTimer = #"{"id":"00000000-0000-0000-0000-0000000000A2","kind":"timer","origin":"automatic","start_utf16":25,"length_utf16":13,"surface_text":"10-15 minutes","ingredient_id":null,"minimum_seconds":600,"maximum_seconds":900}"#

/// Bread whose one step carries `annotations`, raw JSON as the API returns them.
private func annotatedBread(_ annotations: [String] = [flourNote, saltNote, restTimer]) throws -> Recipe {
    try JSONDecoder().decode(
        Recipe.self,
        from: Data(
            #"""
            {"id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","title":"Bread","source_url":null,"source_name":null,"notes":null,"cover_path":null,"status":"draft","version":1,"created_at":"2026-09-13T00:00:00Z","updated_at":"2026-09-13T00:00:00Z",
             "ingredients":[
               {"id":"00000000-0000-0000-0000-0000000000F1","recipe_id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","position":0,"text":"flour"},
               {"id":"00000000-0000-0000-0000-0000000000F2","recipe_id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","position":1,"text":"salt"}],
             "instructions":[
               {"id":"00000000-0000-0000-0000-0000000000E1","recipe_id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","position":0,"text":"\#(mixText)","annotations":[\#(annotations.joined(separator: ","))]}],
             "recipe_folders":[]}
            """#.utf8
        )
    )
}

struct InstructionAnnotationCodingTests {
    @Test func decodes_an_ingredient_annotation() throws {
        let annotation = try #require(try annotatedBread([flourNote]).instructions.first?.annotations.first)

        #expect(annotation == .ingredient(IngredientAnnotation(
            id: flourNoteID, origin: .manual, startUTF16: 4, lengthUTF16: 5, surfaceText: "flour", ingredientID: flourID
        )))
    }

    @Test func decodes_a_timer_range() throws {
        let annotation = try #require(try annotatedBread([restTimer]).instructions.first?.annotations.first)

        #expect(annotation == .timer(TimerAnnotation(
            id: restTimerID, origin: .automatic, startUTF16: 25, lengthUTF16: 13, surfaceText: "10-15 minutes",
            minimumSeconds: 600, maximumSeconds: 900
        )))
    }

    @Test func instruction_without_annotations_has_none() throws {
        let instruction = try JSONDecoder().decode(
            Instruction.self,
            from: Data(#"{"id":"00000000-0000-0000-0000-0000000000E1","recipe_id":"00000000-0000-0000-0000-000000000001","user_id":"00000000-0000-0000-0000-000000000002","position":0,"text":"Mix."}"#.utf8)
        )

        #expect(instruction.annotations.isEmpty)
    }

    @Test func malformed_annotation_falls_back_to_plain_text() throws {
        let cookware = #"{"id":"00000000-0000-0000-0000-0000000000A9","kind":"cookware","origin":"manual","start_utf16":0,"length_utf16":3,"surface_text":"Mix"}"#

        let instruction = try #require(try annotatedBread([cookware, restTimer]).instructions.first)

        #expect(instruction.text == mixText)
        #expect(instruction.annotations.map(\.id) == [restTimerID])
    }

    @Test func write_sends_annotations_with_the_api_keys() throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase

        let body = try #require(
            JSONSerialization.jsonObject(with: encoder.encode(RecipeWrite(recipe: annotatedBread([flourNote, restTimer]))))
                as? [String: Any]
        )
        let instruction = try #require((body["instructions"] as? [[String: Any]])?.first)
        let annotations = try #require(instruction["annotations"] as? [[String: Any]])

        #expect(annotations[0]["kind"] as? String == "ingredient")
        #expect(annotations[0]["origin"] as? String == "manual")
        #expect(annotations[0]["start_utf16"] as? Int == 4)
        #expect(annotations[0]["length_utf16"] as? Int == 5)
        #expect(annotations[0]["surface_text"] as? String == "flour")
        #expect(annotations[0]["ingredient_id"] as? String == flourID.uuidString)
        #expect(annotations[1]["kind"] as? String == "timer")
        #expect(annotations[1]["minimum_seconds"] as? Int == 600)
        #expect(annotations[1]["maximum_seconds"] as? Int == 900)
    }

    @Test func surface_fits_after_an_emoji() {
        // The emoji is two UTF-16 code units, so "flour" starts at 7.
        let note = InstructionAnnotation.ingredient(IngredientAnnotation(
            id: flourNoteID, origin: .manual, startUTF16: 7, lengthUTF16: 5, surfaceText: "flour", ingredientID: flourID
        ))

        #expect(note.fits("Mix 🥣 flour."))
        #expect(!note.fits("Mix flour."))
    }
}

@MainActor
struct EditorAnnotationTests {
    @Test func editor_keeps_loaded_annotations() throws {
        let recipe = try annotatedBread()
        let editor = RecipeEditorViewModel(recipe: recipe)

        #expect(editor.writeValues(status: .draft).instructions.first?.annotations == recipe.instructions.first?.annotations)
    }

    @Test func removing_an_annotation_is_unsaved_work() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread())

        editor.instructions[0].annotations.removeLast()

        #expect(editor.isDirty)
    }

    @Test func loaded_annotations_are_not_unsaved_work() throws {
        #expect(!RecipeEditorViewModel(recipe: try annotatedBread()).isDirty)
    }

    @Test func deleting_an_ingredient_removes_only_its_annotations() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread())

        editor.removeIngredients(atOffsets: [0])

        #expect(editor.instructions[0].annotations.map(\.id) == [saltNoteID, restTimerID])
        #expect(editor.instructions[0].text == mixText)
    }

    @Test func editing_inside_an_annotation_removes_it() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread())

        editor.instructions[0].text = "Mix flowr and salt, rest 10-15 minutes."

        #expect(editor.instructions[0].annotations.map(\.id) == [saltNoteID, restTimerID])
    }
}

private let mixID = UUID(uuidString: "00000000-0000-0000-0000-0000000000E1")!

private func found(_ json: String) throws -> [FoundAnnotation] {
    try JSONDecoder().decode(FoundAnnotations.self, from: Data(#"{"annotations":[\#(json)]}"#.utf8)).annotations
}

private let foundFlour = #"{"instruction_id":"00000000-0000-0000-0000-0000000000E1","kind":"ingredient","start_utf16":4,"length_utf16":5,"surface_text":"flour","ingredient_id":"00000000-0000-0000-0000-0000000000F1"}"#
private let foundSalt = #"{"instruction_id":"00000000-0000-0000-0000-0000000000E1","kind":"ingredient","start_utf16":14,"length_utf16":4,"surface_text":"salt","ingredient_id":"00000000-0000-0000-0000-0000000000F2"}"#
private let foundRest = #"{"instruction_id":"00000000-0000-0000-0000-0000000000E1","kind":"timer","start_utf16":25,"length_utf16":13,"surface_text":"10-15 minutes","minimum_seconds":600,"maximum_seconds":900}"#

/// An undo manager that groups only what a test wraps, since tests have no
/// run loop to close the automatic groups.
private func undoManager() -> UndoManager {
    let undo = UndoManager()
    undo.groupsByEvent = false
    return undo
}

@MainActor
private func autoAnnotate(_ editor: RecipeEditorViewModel, _ annotations: [FoundAnnotation], undo: UndoManager) -> Int {
    undo.beginUndoGrouping()
    defer { undo.endUndoGrouping() }
    return editor.applyFoundAnnotations(annotations, undoManager: undo)
}

struct FoundAnnotationTests {
    @Test func decodes_an_ingredient_match_as_automatic() throws {
        let match = try #require(try found(foundFlour).first)
        let id = UUID()

        #expect(match.instructionID == mixID)
        #expect(match.annotation(id: id) == .ingredient(IngredientAnnotation(
            id: id, origin: .automatic, startUTF16: 4, lengthUTF16: 5, surfaceText: "flour", ingredientID: flourID
        )))
    }

    @Test func decodes_a_timer_range_as_automatic() throws {
        let match = try #require(try found(foundRest).first)
        let id = UUID()

        #expect(match.annotation(id: id) == .timer(TimerAnnotation(
            id: id, origin: .automatic, startUTF16: 25, lengthUTF16: 13, surfaceText: "10-15 minutes",
            minimumSeconds: 600, maximumSeconds: 900
        )))
    }

    @Test func ingredient_match_without_an_ingredient_is_unusable() throws {
        let match = try #require(try found(#"{"instruction_id":"00000000-0000-0000-0000-0000000000E1","kind":"ingredient","start_utf16":4,"length_utf16":5,"surface_text":"flour"}"#).first)

        #expect(match.annotation(id: UUID()) == nil)
    }
}

@MainActor
struct AutoAnnotateTests {
    @Test func applies_every_match() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))

        let added = autoAnnotate(editor, try found([foundRest, foundFlour, foundSalt].joined(separator: ",")), undo: undoManager())

        #expect(added == 3)
        #expect(editor.instructions[0].annotations.map(\.surfaceText) == ["flour", "salt", "10-15 minutes"])
    }

    @Test func running_again_adds_nothing() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))
        let undo = undoManager()
        let matches = try found([foundFlour, foundRest].joined(separator: ","))
        _ = autoAnnotate(editor, matches, undo: undo)
        let first = editor.instructions[0].annotations

        let added = autoAnnotate(editor, matches, undo: undo)

        #expect(added == 0)
        #expect(editor.instructions[0].annotations == first)
    }

    @Test func manual_annotation_wins_over_an_overlapping_match() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([flourNote]))

        let added = autoAnnotate(editor, try found(foundFlour), undo: undoManager())

        #expect(added == 0)
        #expect(editor.instructions[0].annotations.map(\.id) == [flourNoteID])
    }

    @Test func one_undo_removes_the_whole_run() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([saltNote]))
        let undo = undoManager()
        _ = autoAnnotate(editor, try found([foundFlour, foundRest].joined(separator: ",")), undo: undo)

        undo.undo()

        #expect(editor.instructions[0].annotations.map(\.id) == [saltNoteID])
    }

    @Test func redo_brings_the_run_back() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))
        let undo = undoManager()
        _ = autoAnnotate(editor, try found([foundFlour, foundRest].joined(separator: ",")), undo: undo)
        let applied = editor.instructions[0].annotations

        undo.undo()
        undo.redo()

        #expect(editor.instructions[0].annotations == applied)
    }

    @Test func undo_names_the_action() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))
        let undo = undoManager()

        _ = autoAnnotate(editor, try found(foundFlour), undo: undo)

        #expect(undo.undoActionName == "Auto Annotate")
    }

    @Test func run_with_no_matches_leaves_nothing_to_undo() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))
        let undo = undoManager()

        _ = autoAnnotate(editor, [], undo: undo)

        #expect(undo.undoActionName.isEmpty)
    }

    @Test func skips_a_match_whose_text_changed_meanwhile() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))
        editor.instructions[0].text = "Mix flowr and salt, rest 10-15 minutes."

        let added = autoAnnotate(editor, try found([foundFlour, foundSalt].joined(separator: ",")), undo: undoManager())

        #expect(added == 1)
        #expect(editor.instructions[0].annotations.map(\.surfaceText) == ["salt"])
    }

    @Test func skips_a_link_to_an_ingredient_deleted_meanwhile() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))
        editor.removeIngredients(atOffsets: [0])

        let added = autoAnnotate(editor, try found(foundFlour), undo: undoManager())

        #expect(added == 0)
    }

    @Test func summary_counts_the_matches_added() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))

        _ = autoAnnotate(editor, try found([foundFlour, foundRest].joined(separator: ",")), undo: undoManager())

        #expect(editor.autoAnnotateSummary == "Annotated 2 matches.")
    }

    @Test func summary_says_when_nothing_was_new() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([flourNote]))

        _ = autoAnnotate(editor, try found(foundFlour), undo: undoManager())

        #expect(editor.autoAnnotateSummary == "No new matches.")
    }

    @Test func undo_clears_the_summary() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))
        let undo = undoManager()
        _ = autoAnnotate(editor, try found(foundFlour), undo: undo)

        undo.undo()

        #expect(editor.autoAnnotateSummary == nil)
    }

    @Test func auto_annotating_is_unsaved_work() throws {
        let editor = RecipeEditorViewModel(recipe: try annotatedBread([]))

        _ = autoAnnotate(editor, try found(foundFlour), undo: undoManager())

        #expect(editor.isDirty)
    }
}
