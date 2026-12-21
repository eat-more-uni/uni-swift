import Foundation

@main
struct InternalPrototypeHarness {
    @MainActor static func main() {
        var failed = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            if condition() { print("PASS: \(name)") }
            else { print("FAIL: \(name)"); failed += 1 }
        }

        let sample = InternalPrototypeDraft.parse(InternalPrototypeDraft.sampleText)
        check(sample.title == "Lemon white beans" && sample.ingredients.contains("1/2 lemon") && sample.instructions.contains("Finish with lemon juice."), "sample retains title, ingredients and instructions")
        let partial = InternalPrototypeDraft.parse("Toast\r\nINGREDIENTS:\r\n1 slice bread\r\n")
        check(partial.title == "Toast" && partial.ingredients == "1 slice bread" && partial.instructions.isEmpty, "CRLF + partial evidence, without invented steps")
        let alternate = InternalPrototypeDraft.parse("Tea\n Directions: \n  Pour over leaves. \n  Rest. \n")
        check(alternate.ingredients.isEmpty && alternate.instructions == "Pour over leaves.\nRest.", "recognized alternate heading and ordered multiline steps")
        check(!InternalPrototypeDraft.parse(" \n Ingredients:\n Steps:\n").hasContent, "headings and whitespace alone cannot create a draft")
        let headingFirst = InternalPrototypeDraft.parse("Steps:\nBring water to a boil.\n")
        check(headingFirst.title.isEmpty && headingFirst.instructions == "Bring water to a boil.", "missing title stays missing")
        let inlineSteps = InternalPrototypeDraft.parse("Tea\nSteps: Boil water.")
        check(inlineSteps.title == "Tea" && inlineSteps.instructions == "Boil water.", "plain text with inline steps keeps title and steps")
        let structuredPhoto = "Toast\nIngredients: 1 slice bread\nDirections: Toast the bread."
        let photoDraft = InternalPrototypeDraft.fromMediaText(structuredPhoto, kind: .photo)
        check(photoDraft?.title == "Toast" && photoDraft?.ingredients == "1 slice bread" && photoDraft?.instructions == "Toast the bread.", "photo prefill maps labeled fields including inline content")
        check(photoDraft?.evidence == .init(kind: .photo, text: structuredPhoto) && sample.evidence == nil, "recognized photo evidence is separated from the draft fields")
        let unstructured = "1 cup flour\nMix and bake at 180°C."
        let ambiguous = InternalPrototypeDraft.fromMediaText(unstructured, kind: .photo)
        check(ambiguous?.hasContent == false && ambiguous?.evidence?.text == unstructured, "unlabeled photo text stays visible without inventing a title or saving an empty draft")
        for kind: InternalPrototypeDraft.Evidence.Kind in [.photo, .audio, .video] {
            check(InternalPrototypeDraft.fromMediaText(" \n\r ", kind: kind) == nil, "blank \(kind) evidence does not open a draft")
        }
        let words = "Add two eggs and then stir."
        let audioDraft = InternalPrototypeDraft.fromMediaText(words, kind: .audio)
        let videoDraft = InternalPrototypeDraft.fromMediaText(structuredPhoto, kind: .video)
        check(audioDraft?.hasContent == false && audioDraft?.evidence == .init(kind: .audio, text: words), "audio preserves the speech separately instead of guessing fields")
        check(videoDraft?.hasContent == false && videoDraft?.evidence == .init(kind: .video, text: structuredPhoto), "video provenance is preserved and transcript is not treated as labeled OCR")

        var session = InternalPrototypeSession<String>()
        var edit = sample
        edit.title = "White beans, edited"
        edit.instructions += "\nServe warm."
        check(session.draft == nil && session.posts.isEmpty, "previewing and editing do not save a recipe or create a post")
        check(session.keep(edit) && session.draft == edit, "explicit keep reopens the edited draft")
        check(!session.keep(InternalPrototypeDraft()) && session.draft == edit, "empty edit cannot overwrite a kept draft")
        if var audio = audioDraft {
            check(!session.keep(audio) && session.draft == edit, "keeping evidence alone never replaces a saved draft")
            audio.instructions = words
            check(session.keep(audio) && session.draft?.instructions == words && session.draft?.evidence?.kind == .audio, "explicit editing keeps media provenance with the reviewed recipe")
        } else {
            check(false, "a non-blank audio fixture produced an editable draft")
        }
        check(session.addPhoto("A", caption: "  Dinner  ") && session.addPhoto("B", caption: ""), "captions optional and photo addition explicit")
        check(session.posts.map(\.photo) == ["B", "A"] && session.posts.last?.caption == "Dinner" && Set(session.posts.map(\.id)).count == 2, "newest first, clean caption, stable unique row identity")
        for i in 2..<InternalPrototypeSession<String>.photoLimit { _ = session.addPhoto(String(i), caption: "") }
        let before = session.posts.map(\.id)
        check(!session.canAddPhoto && !session.addPhoto("Overflow", caption: "") && before == session.posts.map(\.id), "photo cap leaves existing posts intact")
        let newSession = InternalPrototypeSession<String>()
        check(newSession.posts.isEmpty && newSession.draft == nil, "new session does not inherit photos or a draft")
        print("RESULT: \(failed) failed assertions; pure Swift session model, not an iOS build")
        if failed != 0 { exit(1) }
    }
}
