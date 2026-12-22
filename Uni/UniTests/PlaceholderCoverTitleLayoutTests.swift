import Foundation
import Testing
@testable import Uni

@MainActor
struct PlaceholderCoverTitleLayoutTests {
    @Test(arguments: [CGFloat(-1), .nan, .infinity])
    func unusableHeightDoesNotLayOutText(height: CGFloat) {
        #expect(PlaceholderCoverTitleLayout(title: "Seeded soup", width: 200, height: height).lines.isEmpty)
    }

    @Test func normalBoundsFitEveryWord() {
        let lines = PlaceholderCoverTitleLayout(title: "Seeded soup", width: 200).lines
        #expect(lines.map(\.text).joined(separator: " ") == "Seeded soup")
        #expect(lines.allSatisfy { $0.fontSize.isFinite && $0.fontSize > 0 })
    }
}
