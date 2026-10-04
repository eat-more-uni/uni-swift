import CoreGraphics
import Testing
@testable import Uni

struct CoverZoomGeometryTests {
    private let screen = CGRect(x: 0, y: 0, width: 402, height: 874)
    private var center: CGPoint { CGPoint(x: screen.midX, y: screen.midY) }

    /// Where UIKit draws `rect` once a view centred on `center` takes `transform`.
    private func place(_ rect: CGRect, with transform: CGAffineTransform) -> CGRect {
        rect.offsetBy(dx: -center.x, dy: -center.y)
            .applying(transform)
            .offsetBy(dx: center.x, dy: center.y)
    }

    private func expectClose(_ actual: CGRect, _ expected: CGRect) {
        #expect(abs(actual.minX - expected.minX) < 0.001)
        #expect(abs(actual.minY - expected.minY) < 0.001)
        #expect(abs(actual.width - expected.width) < 0.001)
        #expect(abs(actual.height - expected.height) < 0.001)
    }

    @Test func gallery_zoom_lands_tile_on_hero() throws {
        let tile = CGRect(x: 8, y: 300, width: 193, height: 258)
        let hero = CGRect(x: 8, y: 72, width: 386, height: 516)

        let transform = try #require(CoverZoomGeometry.transform(mapping: tile, onto: hero, around: center))

        expectClose(place(tile, with: transform), hero)
    }

    @Test func detail_zoom_lands_hero_on_tile() throws {
        let tile = CGRect(x: 201, y: 420, width: 193, height: 145)
        let hero = CGRect(x: 8, y: 72, width: 386, height: 290)

        let transform = try #require(CoverZoomGeometry.transform(mapping: hero, onto: tile, around: center))

        expectClose(place(hero, with: transform), tile)
    }

    @Test func zooms_tile_partly_below_screen() throws {
        let tile = CGRect(x: 201, y: 800, width: 193, height: 258)
        let hero = CGRect(x: 8, y: 72, width: 386, height: 516)

        let transform = try #require(CoverZoomGeometry.transform(mapping: tile, onto: hero, around: center))

        expectClose(place(tile, with: transform), hero)
    }

    @Test func rejects_tile_with_no_width() {
        let tile = CGRect(x: 8, y: 300, width: 0, height: 250)

        #expect(CoverZoomGeometry.transform(mapping: tile, onto: screen, around: center) == nil)
    }

    @Test func rejects_tile_with_no_height() {
        let tile = CGRect(x: 8, y: 300, width: 187, height: 0)

        #expect(CoverZoomGeometry.transform(mapping: tile, onto: screen, around: center) == nil)
    }

    @Test func hero_keeps_tile_shape_inside_bezel() throws {
        let tile = CGRect(x: 207, y: 300, width: 100, height: 150)

        let hero = try #require(
            CoverZoomGeometry.heroFrame(for: tile, containerWidth: 402, inset: 8, top: 72)
        )

        expectClose(hero, CGRect(x: 8, y: 72, width: 386, height: 579))
    }

    @Test func hero_needs_a_tile_with_area() {
        #expect(CoverZoomGeometry.heroFrame(for: .zero, containerWidth: 402, inset: 8, top: 72) == nil)
    }

    @Test func sliver_of_cover_counts_as_showing() {
        let hero = CGRect(x: 8, y: -515, width: 386, height: 516)

        #expect(CoverZoomGeometry.showsCover(hero, in: screen))
    }

    @Test func cover_scrolled_above_screen_is_not_showing() {
        let hero = CGRect(x: 8, y: -600, width: 386, height: 516)

        #expect(!CoverZoomGeometry.showsCover(hero, in: screen))
    }

    @Test func cover_touching_top_edge_is_not_showing() {
        let hero = CGRect(x: 8, y: -516, width: 386, height: 516)

        #expect(!CoverZoomGeometry.showsCover(hero, in: screen))
    }

    @Test func stand_in_tile_is_centred() {
        let hero = CGRect(x: 8, y: 72, width: 386, height: 516)

        let tile = CoverZoomGeometry.standInTile(for: hero, in: screen)

        #expect(abs(tile.midX - screen.midX) < 0.001)
        #expect(abs(tile.midY - screen.midY) < 0.001)
    }

    @Test func card_bottom_trails_its_top() {
        let start = CGRect(x: 8, y: 72, width: 386, height: 600)

        let card = CoverZoomGeometry.card(from: start, to: screen, progress: 1, bottomProgress: 0.5)

        expectClose(card, CGRect(x: 0, y: 0, width: 402, height: 773))
    }

    @Test func card_never_turns_inside_out() {
        let start = CGRect(x: 8, y: 400, width: 386, height: 100)

        let card = CoverZoomGeometry.card(from: start, to: screen, progress: 0, bottomProgress: -2)

        #expect(card.height == 0)
    }

    @Test func spring_starts_where_released() {
        let spring = CoverZoomSpring(response: 0.5, dampingRatio: 0.86)

        #expect(spring.displacement(from: -1, velocity: 0, after: 0) == -1)
    }

    @Test func spring_settles_at_rest() {
        let spring = CoverZoomSpring(response: 0.5, dampingRatio: 0.86)

        #expect(spring.isSettled(from: -1, velocity: 0, after: 2))
        #expect(!spring.isSettled(from: -1, velocity: 0, after: 0.1))
    }

    @Test func opening_settles_within_seven_tenths_of_a_second() {
        let springs = [CoverZoomCoordinator.Timing.open, CoverZoomCoordinator.Timing.openBottom]

        for spring in springs {
            #expect(spring.isSettled(from: -1, velocity: 0, after: 0.7))
        }
    }

    @Test func critically_damped_spring_settles() {
        let spring = CoverZoomSpring(response: 0.42, dampingRatio: 1)

        #expect(spring.isSettled(from: 1, velocity: -3, after: 2))
    }
}
