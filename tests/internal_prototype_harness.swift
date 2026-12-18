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

        var session = InternalPrototypeSession<String>()
        var edit = sample
        edit.title = "White beans, edited"
        edit.instructions += "\nServe warm."
        check(session.draft == nil && session.posts.isEmpty, "previewing and editing do not save a recipe or create a post")
        check(session.keep(edit) && session.draft == edit, "explicit keep reopens the edited draft")
        check(!session.keep(InternalPrototypeDraft()) && session.draft == edit, "empty edit cannot overwrite a kept draft")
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
