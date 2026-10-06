import Foundation
import Testing
@testable import Uni

private let start = Date(timeIntervalSinceReferenceDate: 0)

/// Settles `cheer` on each step in turn and returns each cheer, if any.
private func cheers(_ cheer: inout StepCheer, _ settles: [(index: Int, after: TimeInterval)]) -> [StepCheer.Cheer?] {
    settles.map { cheer.settle(on: $0.index, at: start.addingTimeInterval($0.after)) }
}

struct StepCheerTests {
    @Test func cheersAForwardStep() {
        var cheer = StepCheer(startingAt: 0)
        #expect(cheers(&cheer, [(1, 0)]) == [.stepComplete])
    }

    @Test func staysQuietOnTheSameOrAnEarlierStep() {
        var cheer = StepCheer(startingAt: 3)
        #expect(cheers(&cheer, [(3, 0), (1, 0)]) == [nil, nil])
    }

    @Test func popsInsteadDuringTheCooldown() {
        var cheer = StepCheer(startingAt: 0)
        #expect(cheers(&cheer, [(1, 0), (2, StepCheer.cooldown - 0.1)]) == [.stepComplete, .success])
    }

    @Test func popsOnEveryForwardStepDuringTheCooldown() {
        var cheer = StepCheer(startingAt: 0)
        #expect(cheers(&cheer, [(1, 0), (2, 1), (3, 2), (2, 2.5)]) == [.stepComplete, .success, .success, nil])
    }

    @Test func cheersAgainAfterTheCooldown() {
        var cheer = StepCheer(startingAt: 0)
        #expect(cheers(&cheer, [(1, 0), (2, 1), (3, StepCheer.cooldown)]) == [.stepComplete, .success, .stepComplete])
    }

    @Test func measuresForwardFromWhereTheCookLastSettled() {
        var cheer = StepCheer(startingAt: 4)
        #expect(cheers(&cheer, [(2, 0), (3, 1)]) == [nil, .stepComplete])
    }
}
