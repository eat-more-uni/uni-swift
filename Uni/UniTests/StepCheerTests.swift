import Foundation
import Testing
@testable import Uni

/// Settles `cheer` on each step in turn and returns each cheer, if any.
private func cheers(_ cheer: inout StepCheer, _ indices: [Int]) -> [StepCheer.Cheer?] {
    indices.map { cheer.settle(on: $0) }
}

struct StepCheerTests {
    @Test func completesAForwardStep() {
        var cheer = StepCheer(startingAt: 0)
        #expect(cheers(&cheer, [1]) == [.stepComplete])
    }

    @Test func popsABackwardStep() {
        var cheer = StepCheer(startingAt: 3)
        #expect(cheers(&cheer, [2]) == [.success])
    }

    @Test func staysQuietOnTheSameStep() {
        var cheer = StepCheer(startingAt: 3)
        #expect(cheers(&cheer, [3]) == [nil])
    }

    @Test func cheersEverySnapWithoutACooldown() {
        var cheer = StepCheer(startingAt: 0)
        #expect(cheers(&cheer, [1, 2, 3, 2, 2, 4]) == [.stepComplete, .stepComplete, .stepComplete, .success, nil, .stepComplete])
    }
}
