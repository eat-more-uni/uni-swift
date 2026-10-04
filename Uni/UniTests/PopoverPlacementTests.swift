import SwiftUI
import Testing
@testable import Uni

@MainActor
struct PopoverPlacementTests {
    private let screen = CGSize(width: 400, height: 800)
    private let safe = EdgeInsets(top: 60, leading: 0, bottom: 34, trailing: 0)
    private let popover = CGSize(width: 280, height: 200)

    @Test func sits_under_the_chip_when_it_fits() {
        let origin = UniPopoverPlacement.origin(for: popover, under: CGRect(x: 100, y: 300, width: 80, height: 24), in: screen, safe: safe)

        #expect(origin.y == 324 + UniPopoverMetrics.gap)
    }

    @Test func flips_above_a_chip_near_the_bottom() {
        let chip = CGRect(x: 100, y: 700, width: 80, height: 24)

        let origin = UniPopoverPlacement.origin(for: popover, under: chip, in: screen, safe: safe)

        #expect(origin.y == 700 - UniPopoverMetrics.gap - 200)
    }

    @Test func stays_on_screen_when_neither_side_fits() {
        let tall = CGSize(width: 280, height: 640)

        let origin = UniPopoverPlacement.origin(for: tall, under: CGRect(x: 100, y: 400, width: 80, height: 24), in: screen, safe: safe)

        #expect(origin.y >= safe.top)
        #expect(origin.y + tall.height <= screen.height - safe.bottom)
    }

    @Test func never_runs_past_the_side_edges() {
        let origin = UniPopoverPlacement.origin(for: popover, under: CGRect(x: 370, y: 300, width: 30, height: 24), in: screen, safe: safe)

        #expect(origin.x + popover.width <= screen.width)
    }
}
