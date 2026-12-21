import Foundation
import Testing
@testable import Uni

@MainActor
struct PlaceholderCoverTitleLayoutTests {
    @Test func unusableBoundsDoNotLayOutText() {
        #expect(PlaceholderCoverTitleLayout(title: "Seeded soup", width: 0).lines.isEmpty)
        #expect(PlaceholderCoverTitleLayout(title: "Seeded soup", width: 200, height: 0).lines.isEmpty)
        #expect(PlaceholderCoverTitleLayout(title: "Seeded soup", width: 0.01).lines.isEmpty)
    }

    @Test func normalBoundsFitEveryWord() {
        let lines = PlaceholderCoverTitleLayout(title: "Seeded soup", width: 200).lines
        #expect(lines.map(\.text).joined(separator: " ") == "Seeded soup")
        #expect(lines.allSatisfy { $0.fontSize.isFinite && $0.fontSize > 0 })
    }
}
