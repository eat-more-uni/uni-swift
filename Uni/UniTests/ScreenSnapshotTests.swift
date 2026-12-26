import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import Uni

private enum SnapshotRun {
    static let environment = ProcessInfo.processInfo.environment
    static let isRequested = environment["UNI_SNAPSHOTS"] == "1"
    static let isRecording = environment["UNI_RECORD_SNAPSHOTS"] == "1"
    static let deviceModel = "iPhone18,1"
    static let systemVersion = "26.5"
}

private struct ScreenNeverSettled: Error {}

@MainActor
@Suite(.serialized, .enabled(if: SnapshotRun.isRequested, "Run scripts/verify-snapshots"))
struct ScreenSnapshotTests {
    init() throws {
        try #require(SnapshotRun.environment["SIMULATOR_MODEL_IDENTIFIER"] == SnapshotRun.deviceModel)
        try #require(UIDevice.current.systemVersion == SnapshotRun.systemVersion)
    }

    @Test func kitchen() async throws {
        let store = try await loadedStore()
        try await verify(LibraryView(store: store, onNewRecipe: {}), named: "default")
    }

    @Test func kitchen_with_the_largest_text() async throws {
        let store = try await loadedStore()
        try await verify(
            LibraryView(store: store, onNewRecipe: {}), named: "largest-text",
            textSize: .accessibilityExtraExtraExtraLarge
        )
    }

    @Test func recipe_detail() async throws {
        let store = try await loadedStore()
        let recipe = try #require(store.recipes.first { $0.title == "Seeded soup" })
        try await verify(RecipeDetailView(store: store, recipe: recipe), named: "default")
    }

    @Test func drafts() async throws {
        let store = try await loadedStore()
        try await verify(DraftsView(store: store), named: "default")
    }

    @Test func drafts_when_empty() async throws {
        let store = RecipeStore(
            apiClient: APIClient(baseURL: URL(string: "https://example.invalid")!, accessToken: { "token" })
        )
        try await verify(DraftsView(store: store), named: "default")
    }

    private func loadedStore() async throws -> RecipeStore {
        PRFixtureURLProtocol.mode = .library
        let store = PRImportFixture.seededStore()
        await store.load()
        try #require(!store.recipes.isEmpty)
        return store
    }

    private func verify(
        _ screen: some View,
        named name: String,
        textSize: UIContentSizeCategory = .large,
        testName: String = #function
    ) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKeyWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.traitOverrides.preferredContentSizeCategory = textSize
        window.rootViewController = UIHostingController(
            rootView: screen
                .environment(\.locale, Locale(identifier: "en_US"))
                .environment(\.timeZone, TimeZone(identifier: "UTC")!)
        )
        UIView.setAnimationsEnabled(false)
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previousKeyWindow?.makeKey()
            UIView.setAnimationsEnabled(true)
        }

        let image = try await settledImage(of: window)
        withSnapshotTesting(record: SnapshotRun.isRecording ? .all : .never) {
            assertSnapshot(
                of: image, as: .image(precision: 0.999, perceptualPrecision: 0.98),
                named: name, testName: testName
            )
        }
    }

    private func settledImage(of window: UIWindow) async throws -> UIImage {
        var previous: Data?
        var matchingFrames = 0
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(200))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let data = image.pngData()
            matchingFrames = data == previous ? matchingFrames + 1 : 0
            if matchingFrames == 3 { return image }
            previous = data
        }
        throw ScreenNeverSettled()
    }
}
