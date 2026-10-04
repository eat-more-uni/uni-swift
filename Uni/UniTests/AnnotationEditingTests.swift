import Foundation
import Testing
@testable import Uni

private let flourID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!
private let saltID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F2")!

/// "flour" at 4..<9 in "Mix flour and salt."
private let flour = InstructionAnnotation.ingredient(IngredientAnnotation(
    id: UUID(), origin: .manual, startUTF16: 4, lengthUTF16: 5, surfaceText: "flour", ingredientID: flourID
))

struct AnnotationRangeTests {
    /// Where "flour" starts after an edit, or nil when the edit removes it.
    @Test(arguments: [
        ("insert before", NSRange(location: 0, length: 0), 1, 5),
        ("insert an emoji before", NSRange(location: 0, length: 0), 2, 6),
        ("insert at its start", NSRange(location: 4, length: 0), 1, 5),
        ("insert inside", NSRange(location: 6, length: 0), 1, nil),
        ("insert at its end", NSRange(location: 9, length: 0), 1, 4),
        ("insert after", NSRange(location: 12, length: 0), 1, 4),
        ("delete before", NSRange(location: 0, length: 3), 0, 1),
        ("delete right up to its start", NSRange(location: 3, length: 1), 0, 3),
        ("delete its last character", NSRange(location: 8, length: 1), 0, nil),
        ("delete across its end", NSRange(location: 8, length: 2), 0, nil),
        ("delete right after its end", NSRange(location: 9, length: 1), 0, 4),
        ("delete around it", NSRange(location: 2, length: 10), 0, nil),
        ("replace before with longer text", NSRange(location: 0, length: 3), 4, 5),
        ("replace inside", NSRange(location: 5, length: 2), 2, nil),
        ("replace all of it", NSRange(location: 4, length: 5), 5, nil),
        ("replace after", NSRange(location: 14, length: 4), 6, 4),
    ] as [(String, NSRange, Int, Int?)])
    func edit_moves_or_removes_an_annotation(_ name: String, edit: NSRange, insertedLength: Int, start: Int?) {
        let adjusted = AnnotationRanges.adjust([flour], replacing: edit, withLength: insertedLength)

        #expect(adjusted.first?.range.location == start, "\(name)")
        #expect(adjusted.first.map(\.surfaceText) == start.map { _ in "flour" }, "\(name)")
    }

    @Test func edit_only_removes_the_annotations_it_touches() {
        let salt = InstructionAnnotation.ingredient(IngredientAnnotation(
            id: UUID(), origin: .manual, startUTF16: 14, lengthUTF16: 4, surfaceText: "salt", ingredientID: saltID
        ))

        let adjusted = AnnotationRanges.adjust([flour, salt], replacing: NSRange(location: 6, length: 0), withLength: 3)

        #expect(adjusted.map(\.id) == [salt.id])
        #expect(adjusted.first?.range.location == 17)
    }

    @Test func finds_an_insertion_between_two_strings() {
        let edit = AnnotationRanges.edit(from: "Mix flour.", to: "Now mix flour.")

        #expect(edit?.range == NSRange(location: 0, length: 1))
        #expect(edit?.length == 5)
    }

    @Test func finds_no_edit_between_equal_strings() {
        #expect(AnnotationRanges.edit(from: "Mix.", to: "Mix.") == nil)
    }
}

struct DurationTextTests {
    @Test(arguments: [
        ("10 minutes", 600, 600),
        ("1 minute", 60, 60),
        ("5–10 min", 300, 600),
        ("5-10 minutes", 300, 600),
        ("5 to 10 minutes", 300, 600),
        ("1.5 hours", 5400, 5400),
        ("30s", 30, 30),
        (" 2 hrs ", 7200, 7200),
    ] as [(String, Int, Int)])
    func reads_a_duration(_ text: String, minimum: Int, maximum: Int) {
        #expect(DurationText.parse(text) == TimerDuration(minimumSeconds: minimum, maximumSeconds: maximum))
    }

    @Test(arguments: ["about 10 minutes", "0 minutes", "1.5 seconds", "10-5 minutes", "ten minutes", "1 hour 30 minutes", ""])
    func ignores_text_that_is_not_one_duration(_ text: String) {
        #expect(DurationText.parse(text) == nil)
    }

    @Test(arguments: [
        (600, 600, "10 minutes"),
        (60, 60, "1 minute"),
        (300, 600, "5–10 minutes"),
        (3600, 7200, "1–2 hours"),
        (5400, 5400, "90 minutes"),
        (90, 90, "90 seconds"),
        (1, 1, "1 second"),
    ] as [(Int, Int, String)])
    func writes_a_readable_duration(minimum: Int, maximum: Int, text: String) {
        let duration = TimerDuration(minimumSeconds: minimum, maximumSeconds: maximum)

        #expect(DurationText.format(duration) == text)
        #expect(DurationText.parse(text) == duration)
    }
}

@MainActor
struct InstructionEditingTests {
    private func instruction(_ text: String, _ annotations: [InstructionAnnotation] = []) -> RecipeEditorViewModel.EditableInstruction {
        var instruction = RecipeEditorViewModel.EditableInstruction()
        instruction.text = text
        instruction.annotations = annotations
        return instruction
    }

    @Test func typing_before_an_annotation_shifts_it() {
        var step = instruction("Mix flour.", [flour])

        step.replaceText(in: NSRange(location: 0, length: 0), with: "Now ")

        #expect(step.text == "Now Mix flour.")
        #expect(step.annotations.first?.range == NSRange(location: 8, length: 5))
    }

    @Test func typing_inside_an_annotation_removes_it_but_keeps_the_text() {
        var step = instruction("Mix flour.", [flour])

        step.replaceText(in: NSRange(location: 6, length: 0), with: "x")

        #expect(step.text == "Mix flxour.")
        #expect(step.annotations.isEmpty)
    }

    @Test func setting_text_directly_shifts_annotations_too() {
        var step = instruction("Mix flour.", [flour])

        step.text = "Now mix flour."

        #expect(step.annotations.first?.range == NSRange(location: 8, length: 5))
    }

    @Test func linking_a_selection_keeps_its_text() throws {
        var step = instruction("Melt the remaining butter.")

        step.link(ingredientID: flourID, name: "unsalted butter", selection: NSRange(location: 9, length: 16))

        #expect(step.text == "Melt the remaining butter.")
        let link = try #require(step.annotations.first)
        #expect(link == .ingredient(IngredientAnnotation(
            id: link.id, origin: .manual, startUTF16: 9, lengthUTF16: 16, surfaceText: "remaining butter", ingredientID: flourID
        )))
    }

    @Test func linking_at_the_caret_inserts_the_name() throws {
        var step = instruction("Add .")

        let inserted = step.link(ingredientID: flourID, name: " flour ", selection: NSRange(location: 4, length: 0))

        #expect(step.text == "Add flour.")
        #expect(step.annotations.first?.range == NSRange(location: 4, length: 5))
        #expect(inserted == NSRange(location: 4, length: 5))
    }

    @Test func inserting_shifts_later_annotations() {
        let salt = InstructionAnnotation.ingredient(IngredientAnnotation(
            id: UUID(), origin: .automatic, startUTF16: 4, lengthUTF16: 4, surfaceText: "salt", ingredientID: saltID
        ))
        var step = instruction("Add salt.", [salt])

        step.link(ingredientID: flourID, name: "flour", selection: NSRange(location: 4, length: 0))

        #expect(step.text == "Add flour salt.")
        #expect(step.annotations.map(\.surfaceText) == ["flour", "salt"])
        #expect(step.annotations.last?.range.location == 10)
    }

    @Test func inserting_at_the_caret_keeps_words_from_touching() {
        var step = instruction("Bake forIf")

        step.addTimer(TimerDuration(minimumSeconds: 600, maximumSeconds: 600), selection: NSRange(location: 8, length: 0))

        #expect(step.text == "Bake for 10 minutes If")
        #expect(step.annotations.first?.range == NSRange(location: 9, length: 10))
    }

    @Test func deleting_a_chip_deletes_its_annotation_and_words() {
        let salt = InstructionAnnotation.ingredient(IngredientAnnotation(
            id: UUID(), origin: .manual, startUTF16: 14, lengthUTF16: 4, surfaceText: "salt", ingredientID: saltID
        ))
        var step = instruction("Mix flour and salt.", [flour, salt])
        let remaining = salt.span().chip

        let deleted = step.applyDisplayed(
            "Mix  and salt.",
            spans: [UniChipSpan(chip: remaining, range: NSRange(location: 9, length: 4))]
        )

        #expect(deleted)
        #expect(step.text == "Mix  and salt.")
        #expect(step.annotations.map(\.id) == [salt.id])
        #expect(step.annotations.first?.range == NSRange(location: 9, length: 4))
    }

    @Test func linking_over_an_annotation_replaces_it() {
        var step = instruction("Mix flour.", [flour])

        step.link(ingredientID: saltID, name: "salt", selection: NSRange(location: 4, length: 5))

        #expect(step.annotations.count == 1)
        guard case let .ingredient(link) = step.annotations.first else { Issue.record("no link"); return }
        #expect(link.ingredientID == saltID)
    }

    @Test func timing_a_selection_keeps_its_text() throws {
        var step = instruction("Rest about 10 minutes.")

        step.addTimer(TimerDuration(minimumSeconds: 600, maximumSeconds: 600), selection: NSRange(location: 5, length: 16))

        #expect(step.text == "Rest about 10 minutes.")
        let timer = try #require(step.annotations.first)
        #expect(timer.surfaceText == "about 10 minutes")
        #expect(timer.range == NSRange(location: 5, length: 16))
    }

    @Test func timing_at_the_caret_inserts_readable_text() {
        var step = instruction("Rest .")

        step.addTimer(TimerDuration(minimumSeconds: 300, maximumSeconds: 600), selection: NSRange(location: 5, length: 0))

        #expect(step.text == "Rest 5–10 minutes.")
        guard case let .timer(timer) = step.annotations.first else { Issue.record("no timer"); return }
        #expect((timer.minimumSeconds, timer.maximumSeconds, timer.origin) == (300, 600, .manual))
    }

    @Test func selected_duration_is_read_for_a_timer() {
        let step = instruction("Bake 20-25 minutes.")

        #expect(step.duration(in: NSRange(location: 5, length: 13)) == TimerDuration(minimumSeconds: 1200, maximumSeconds: 1500))
    }

    @Test func removing_at_the_caret_keeps_the_text() {
        var step = instruction("Mix flour.", [flour])

        step.removeAnnotations(touching: NSRange(location: 6, length: 0))

        #expect(step.annotations.isEmpty)
        #expect(step.text == "Mix flour.")
    }

    @Test func caret_away_from_annotations_touches_none() {
        let step = instruction("Mix flour now.", [flour])

        #expect(step.annotations(touching: NSRange(location: 11, length: 0)).isEmpty)
        #expect(step.annotations(touching: NSRange(location: 9, length: 0)).count == 1)
    }
}

struct DurationPartsTests {
    @Test func splits_seconds_for_the_wheels() {
        let parts = DurationParts(seconds: 3725)

        #expect((parts.hours, parts.minutes, parts.seconds) == (1, 2, 5))
        #expect(parts.totalSeconds == 3725)
    }

    @Test func under_a_minute_is_only_seconds() {
        let parts = DurationParts(seconds: 59)

        #expect((parts.hours, parts.minutes, parts.seconds) == (0, 0, 59))
    }
}
