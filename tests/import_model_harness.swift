// Linux-only behavioral harness. The runner inserts the unmodified production
// RecipeImportViewModel methods below these dependency doubles, omitting only
// @Observable. This is NOT an iOS build or an Observation integration test.
import Foundation


struct ImportedRecipe: Equatable {
    let title: String
    var imageURL: String? = nil
    var sourceURL = "https://example.com/recipe"
}
struct ImportFailure {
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
    func importRecipe(from url: String) async throws -> ImportedRecipe { try await extract() }
    func importRecipe(text: String, sourceURL: String?) async throws -> ImportedRecipe { try await extract() }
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

@main
struct ImportModelHarness {
    @MainActor static func main() async {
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
        print("RESULT: \(failures) failed assertions")
        if failures != 0 { exit(1) }
    }
}
