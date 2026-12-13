#if UNI_PR_FIXTURE
#if !DEBUG || !targetEnvironment(simulator)
#error("UNI_PR_FIXTURE is restricted to Debug iOS simulator tests")
#endif

import Foundation
import Observation
import SwiftUI

/// Synthetic, in-memory boundary for the supervised PR journey only.
/// No auth, disk cache, inbox, backend, or publishing is available in this build.
@MainActor
@Observable
final class PRImportFixture {
    static let shared = PRImportFixture()
    static let sourceURL = "https://fixture.invalid/recipe"
    private(set) var importCount = 0
    let mode: String
    let seed: Recipe

    private init() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--pr-import-fixture"),
              arguments.indices.contains(index + 1),
              ["cancel", "success"].contains(arguments[index + 1]) else {
            fatalError("Fixture build requires --pr-import-fixture cancel|success")
        }
        mode = arguments[index + 1]
        precondition(Secrets.apiBaseURL.absoluteString == "https://fixture.invalid")
        precondition(Secrets.supabaseURL == "https://fixture.invalid")
        precondition(Secrets.supabasePublishableKey == "synthetic-unused-key")
        seed = try! JSONDecoder().decode(Recipe.self, from: Data(#"""
        {"id":"00000000-0000-0000-0000-000000000001",
         "user_id":"00000000-0000-0000-0000-000000000002",
         "title":"Seeded soup", "status":"published", "version":1,
         "created_at":"2026-01-01T00:00:00Z", "updated_at":"2026-01-01T00:00:00Z"}
        """#.utf8))
    }

    func importedRecipe(from url: String) async throws -> ImportedRecipe {
        precondition(url == Self.sourceURL, "Unexpected fixture source")
        importCount += 1
        if mode == "cancel" {
            // Remains in flight until the real close action cancels its task.
            try await Task.sleep(for: .seconds(60))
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
        return "imports=\(importCount);library=\(library)"
    }
}

struct PRFixtureProbe: View {
    let store: RecipeStore
    var status = "library"

    var body: some View {
        Text("Synthetic PR fixture")
            .font(.caption2)
            .accessibilityIdentifier("pr-fixture-state")
            .accessibilityValue("\(status);\(PRImportFixture.shared.snapshot(store))")
            .allowsHitTesting(false)
    }
}
#endif
