#if DEBUG && targetEnvironment(simulator)
import Foundation
import Observation
import SwiftUI

/// The UI test runner opts in once per app process, before normal startup.
@MainActor
@Observable
final class PRImportFixture {
    private enum Mode: String { case cancel, success }

    static let current: PRImportFixture? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--pr-import-fixture") else { return nil }
        guard arguments.indices.contains(flag + 1), let mode = Mode(rawValue: arguments[flag + 1]) else {
            fatalError("Expected --pr-import-fixture cancel|success")
        }
        return PRImportFixture(mode: mode)
    }()

    private static let sourceURL = "https://fixture.invalid/recipe"
    private let mode: Mode
    private var importCount = 0
    private var cancellationCount = 0

    @ObservationIgnored private(set) lazy var store: RecipeStore = {
        let seed = try! JSONDecoder().decode(Recipe.self, from: Data(#"""
        {"id":"00000000-0000-0000-0000-000000000001",
         "user_id":"00000000-0000-0000-0000-000000000002",
         "title":"Seeded soup", "status":"published", "version":1,
         "created_at":"2026-01-01T00:00:00Z", "updated_at":"2026-01-01T00:00:00Z"}
        """#.utf8))
        return RecipeStore(
            apiClient: APIClient(baseURL: URL(string: "https://fixture.invalid")!) {
                // APIClient requests a token before sending any request, including writes.
                fatalError("API requests are unavailable in the PR import journey")
            },
            recipes: [seed],
            loadLibrary: { ([seed], []) },
            fetchRecipe: { id in
                precondition(id == seed.id)
                return seed
            },
            importURL: self.importedRecipe(from:)
        )
    }()

    private init(mode: Mode) {
        self.mode = mode
    }

    private func importedRecipe(from url: String) async throws -> ImportedRecipe {
        precondition(url == Self.sourceURL, "Unexpected fixture source")
        importCount += 1
        if mode == .cancel {
            // Remain in flight until the real close action cancels the task.
            do {
                try await Task.sleep(for: .seconds(60))
            } catch is CancellationError {
                cancellationCount += 1
                throw CancellationError()
            }
            fatalError("Cancel fixture was not cancelled")
        }
        return ImportedRecipe(
            sourceURL: url, sourceName: "Synthetic fixture", title: "Fixture noodles",
            ingredients: [.init(text: "Synthetic noodles")],
            instructions: ["Stir the synthetic noodles."], imageURL: nil, warnings: []
        )
    }

    func snapshot(_ store: RecipeStore) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let library = try! encoder.encode(store.recipes).base64EncodedString()
        return "imports=\(importCount);cancelled=\(cancellationCount);library=\(library)"
    }
}

struct PRFixtureProbe: View {
    let store: RecipeStore
    let surface: String
    var status = ""

    var body: some View {
        if let fixture = PRImportFixture.current {
            Text("Synthetic PR fixture")
                .font(.caption2)
                .accessibilityIdentifier("pr-fixture-\(surface)")
                .accessibilityValue("\(status.isEmpty ? surface : status);\(fixture.snapshot(store))")
                .allowsHitTesting(false)
        }
    }
}
#endif
