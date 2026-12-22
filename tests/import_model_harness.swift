// Linux-only behavioral harness. The runner inserts the unmodified production
// RecipeImportViewModel methods below these dependency doubles, omitting only
// @Observable. This is NOT an iOS build or an Observation integration test.
import Foundation


nonisolated struct RecipeWrite {
    enum Status { case draft }
    enum Origin { case imported }
    let title: String
    let sourceURL: String?
    let sourceName: String?
    let notes: String?
    let status: Status
    let origin: Origin
    let ingredients: [IngredientWrite]
    let instructions: [InstructionWrite]
}
nonisolated struct IngredientWrite {
    let id: UUID
    let text: String
    let quantity: String?
    let unit: String?
}
nonisolated struct InstructionWrite {
    let id: UUID
    let text: String
}
extension ImportedRecipe {
    init(title: String, imageURL: String? = nil) {
        self.init(sourceURL: "https://example.com/recipe", sourceName: nil, title: title,
                  ingredients: [], instructions: [], imageURL: imageURL, warnings: [])
    }
}
struct ImportFailure: Error {
    let code: String
    let message: String
}
enum RecipeError: Error { case importFailed(ImportFailure) }
enum CoverError: Error { case notImage }
struct UTType { init?(mimeType: String) {} }
enum CoverUpload {
    static func prepareImportedCover(data: Data, contentTypes: [UTType], sourceURL: String) throws -> Data {
        data
    }
}
@MainActor
final class RecipeStore {
    var extract: () async throws -> ImportedRecipe = { ImportedRecipe(title: "Toast") }
    var fetchCover: () async throws -> (data: Data, contentType: String) = { (Data([1]), "image/jpeg") }
    private(set) var texts: [(text: String, source: String?)] = []
    func importRecipe(from url: String) async throws -> ImportedRecipe { try await extract() }
    func importRecipe(text: String, sourceURL: String?) async throws -> ImportedRecipe {
        texts.append((text, sourceURL))
        return try await extract()
    }
    func importCover(from url: String) async throws -> (data: Data, contentType: String) { try await fetchCover() }
}
@MainActor
final class Gate {
    private var continuation: CheckedContinuation<Void, Never>?
    var entered = false
    func wait() async {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            entered = true
        }
    }
    func release() { continuation?.resume(); continuation = nil }
    func waitUntilEntered() async { while !entered { await Task.yield() } }
}

// PRODUCTION_MODEL

struct CaptionFixture: Decodable {
    let platform: String
    let url: String
    let caption: String
    let recipe: ImportedRecipe
}

@main
struct ImportModelHarness {
    @MainActor static func main() async throws {
        var failures = 0
        func check(_ value: Bool, _ label: String) {
            print("\(value ? "PASS" : "FAIL"): \(label)")
            if !value { failures += 1 }
        }
        do {
            let gate = Gate()
            let store = RecipeStore()
            var extractions = 0
            store.extract = {
                extractions += 1
                return ImportedRecipe(title: "Cancelled before start")
            }
            let model = RecipeImportViewModel()
            model.url = "https://example.com/recipe"
            let task = Task {
                await gate.wait()
                await model.start(using: store)
            }
            await gate.waitUntilEntered()
            task.cancel()
            gate.release()
            await task.value
            check(extractions == 0 && !model.isImporting && model.result == nil,
                  "already-cancelled task does not start extraction")
        }
        // Cancellation of the Task alone used to leave isImporting stuck true.
        do {
            let gate = Gate()
            let store = RecipeStore()
            store.extract = { await gate.wait(); return ImportedRecipe(title: "Cancelled") }
            let model = RecipeImportViewModel()
            model.url = "https://example.com/recipe"
            let task = Task { await model.start(using: store) }
            await gate.waitUntilEntered()
            task.cancel()
            gate.release()
            await task.value
            check(!model.isImporting && model.result == nil && model.failure == nil,
                  "task cancellation releases importing state without a result")
        }
        do {
            let store = RecipeStore()
            store.extract = { ImportedRecipe(title: "Toast", imageURL: "https://example.com/cover") }
            store.fetchCover = { throw CancellationError() }
            let model = RecipeImportViewModel()
            model.url = "https://example.com/recipe"
            await model.start(using: store)
            check(!model.isImporting && model.result == nil, "cover cancellation releases importing state")
        }
        // The old cover arrives after a newer import has already finished.
        for fails in [false, true] {
            let gate = Gate()
            let store = RecipeStore()
            store.extract = { ImportedRecipe(title: "Old", imageURL: "https://example.com/old") }
            store.fetchCover = {
                await gate.wait()
                if fails { throw CoverError.notImage }
                return (Data([9]), "image/jpeg")
            }
            let model = RecipeImportViewModel()
            model.url = "https://example.com/old"
            let old = Task { await model.start(using: store) }
            await gate.waitUntilEntered()
            store.extract = { ImportedRecipe(title: "New") }
            model.url = "https://example.com/new"
            await model.start(using: store)
            gate.release()
            await old.value
            check(model.result?.title == "New" && model.coverData == nil && model.coverWarning == nil,
                  "stale cover \(fails ? "failure" : "success") cannot contaminate next import")
        }
        do {
            let store = RecipeStore()
            store.extract = { ImportedRecipe(title: "Toast", imageURL: "https://example.com/cover") }
            store.fetchCover = { throw CoverError.notImage }
            let model = RecipeImportViewModel()
            model.url = "https://example.com/recipe"
            await model.start(using: store)
            check(model.result?.title == "Toast" && model.coverWarning == "Cover image" && !model.isImporting,
                  "current cover failure keeps reviewable result")
        }
        do {
            let gate = Gate()
            let store = RecipeStore()
            store.extract = { await gate.wait(); return ImportedRecipe(title: "Cancelled") }
            let model = RecipeImportViewModel()
            model.url = "https://example.com/recipe"
            let task = Task { await model.start(using: store) }
            await gate.waitUntilEntered()
            model.cancel()
            gate.release()
            await task.value
            check(model.result == nil && !model.isImporting, "explicit dismissal ignores late extraction")
        }
        do {
            let gate = Gate()
            let store = RecipeStore()
            store.extract = { await gate.wait(); return ImportedRecipe(title: "Old") }
            let model = RecipeImportViewModel()
            model.url = "https://example.com/old"
            let old = Task { await model.start(using: store) }
            await gate.waitUntilEntered()
            let newGate = Gate()
            store.extract = { await newGate.wait(); return ImportedRecipe(title: "New") }
            model.url = "https://example.com/new"
            let new = Task { await model.start(using: store) }
            await newGate.waitUntilEntered()
            gate.release()
            await old.value
            check(model.isImporting && model.result == nil, "old cleanup cannot stop current request")
            newGate.release()
            await new.value
            check(model.result?.title == "New" && !model.isImporting, "new request completes after supersession")
        }
        do {
            let model = RecipeImportViewModel()
            let store = RecipeStore()
            model.url = "https://example.com/unrelated"
            model.text = "Leftover manual text"
            model.importingText = true
            await model.start(using: store, readPhoto: { "  Toast\n1 slice of bread\nToast until golden.  " })
            check(store.texts.count == 1 && store.texts.first?.text == "Toast\n1 slice of bread\nToast until golden."
                    && store.texts.first?.source == nil && model.result?.title == "Toast" && !model.isImporting,
                  "photo sends only recognized text to the text importer, without stale attribution")
            await model.start(using: store)
            check(!model.isPhotoImport && store.texts.last?.text == "Leftover manual text"
                    && store.texts.last?.source == "https://example.com/unrelated",
                  "manual text remains independent of photo import")
        }
        for (input, code) in [(" \n\t ", "no_recipe_found"), (String(repeating: "x", count: 8_001), "too_large")] {
            let model = RecipeImportViewModel()
            let store = RecipeStore()
            await model.start(using: store, readPhoto: { input })
            check(model.isPhotoImport && model.failure?.code == code && store.texts.isEmpty && !model.isImporting,
                  "invalid photo text (\(code)) never reaches the store")
        }
        do {
            let model = RecipeImportViewModel()
            let store = RecipeStore()
            let gate = Gate()
            let task = Task {
                await model.start(using: store, readPhoto: { await gate.wait(); return "Late photo text" })
            }
            await gate.waitUntilEntered()
            model.reset() // Invalidate the request independently of Task cancellation.
            model.url = "https://example.com/replacement"
            store.extract = { ImportedRecipe(title: "Replacement") }
            await model.start(using: store)
            gate.release()
            await task.value
            check(store.texts.isEmpty && model.result?.title == "Replacement" && !model.isPhotoImport,
                  "late photo completion cannot send a request or replace a newer import")
        }
        do {
            let model = RecipeImportViewModel()
            let store = RecipeStore()
            await model.start(using: store, readPhoto: { throw CancellationError() })
            check(model.failure == nil && model.result == nil && !model.isImporting && store.texts.isEmpty,
                  "cancelled photo works without an error or a store request")
            store.extract = { throw RecipeError.importFailed(ImportFailure(code: "no_recipe_found", message: "Not a recipe")) }
            await model.start(using: store, readPhoto: { "Some text" })
            check(model.failure?.message == "Not a recipe" && !model.isImporting && model.result == nil,
                  "photo preserves the text service's normal failure and releases progress")
        }
        let fixtures = try JSONDecoder().decode(
            [CaptionFixture].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        )
        check(fixtures.map(\.platform) == ["TikTok", "Instagram"], "both platform fixtures loaded")
        for fixture in fixtures {
            let model = RecipeImportViewModel()
            let store = RecipeStore()
            let needsCaption = RecipeError.importFailed(ImportFailure(code: "social_caption_required", message: "Paste the caption"))
            store.extract = { throw needsCaption }
            model.url = " \(fixture.url) "
            model.text = "Unrelated text"
            await model.start(using: store)
            check(model.isSocialCaption && model.importingText && model.text.isEmpty && model.failure == nil
                    && model.result == nil && !model.isImporting && store.texts.isEmpty,
                  "\(fixture.platform) link requests caption without a draft")
            check(model.socialPostLink?.query == nil && model.socialPostLink?.fragment == nil
                    && model.socialPostLink?.host() != nil,
                  "\(fixture.platform) source can be opened without tracking parameters")
            model.text = fixture.caption
            store.extract = {
                throw RecipeError.importFailed(ImportFailure(code: "no_recipe_found", message: "Cannot read caption"))
            }
            await model.start(using: store)
            check(model.result == nil && model.failure?.code == "no_recipe_found",
                  "\(fixture.platform) empty result never offers a fabricated draft")
            model.switchToText()
            check(model.text == fixture.caption && model.isSocialCaption && model.failure == nil,
                  "\(fixture.platform) edit retains caption and source for retry")
            store.extract = { fixture.recipe }
            await model.start(using: store)
            let draft = model.result?.draft
            check(store.texts.last?.text == fixture.caption && store.texts.last?.source == fixture.url,
                  "\(fixture.platform) caption uses existing text request with source link")
            check(draft?.status == .draft && draft?.title == fixture.recipe.title
                    && draft?.sourceURL == fixture.recipe.sourceURL && draft?.sourceName == fixture.recipe.sourceName
                    && draft?.ingredients.map(\.text) == fixture.recipe.ingredients.map(\.text)
                    && draft?.ingredients.map(\.quantity) == fixture.recipe.ingredients.map(\.quantity)
                    && draft?.instructions.map(\.text) == fixture.recipe.instructions
                    && model.coverData == nil && !model.isImporting,
                  "\(fixture.platform) model maps the exact recipe into the existing unsaved draft")
            let omissionNotice = "Some caption lines (compare with the original)"
            check(model.result?.warningMessages.contains(omissionNotice) == (fixture.platform == "Instagram"),
                  "\(fixture.platform) import summary flags only ambiguous caption text")
            model.reset()
            check(!model.isSocialCaption && model.socialPostLink == nil && model.url.isEmpty && model.result == nil,
                  "\(fixture.platform) start over clears caption and attribution")

            let gate = Gate()
            store.extract = { await gate.wait(); throw needsCaption }
            model.url = fixture.url
            let cancelled = Task { await model.start(using: store) }
            await gate.waitUntilEntered()
            model.cancel()
            gate.release()
            await cancelled.value
            check(!model.isSocialCaption && model.failure == nil && model.result == nil,
                  "\(fixture.platform) cancellation ignores late caption request")

            let resetGate = Gate()
            store.extract = { throw needsCaption }
            await model.start(using: store)
            model.text = fixture.caption
            store.extract = { await resetGate.wait(); return fixture.recipe }
            let resetRequest = Task { await model.start(using: store) }
            await resetGate.waitUntilEntered()
            model.reset()
            resetGate.release()
            await resetRequest.value
            check(!model.isSocialCaption && !model.isImporting && model.result == nil
                    && model.failure == nil && model.url.isEmpty && model.text.isEmpty,
                  "\(fixture.platform) reset cannot be overwritten by a late caption result")
        }
        print("RESULT: \(failures) failed assertions")
        if failures != 0 { exit(1) }
    }
}
