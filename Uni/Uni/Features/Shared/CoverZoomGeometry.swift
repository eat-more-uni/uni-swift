import CoreGraphics
import Foundation

/// The math behind opening a recipe out of its gallery cover. The gallery
/// and the recipe move as one camera: whatever carries the tile's cover onto
/// the recipe's cover carries everything around it too.
nonisolated enum CoverZoomGeometry {
    /// A uniform scale and move that lands `source` on `target`, for a view
    /// that UIKit transforms around `center`. Nil when either rect has no
    /// area to scale from.
    static func transform(
        mapping source: CGRect,
        onto target: CGRect,
        around center: CGPoint
    ) -> CGAffineTransform? {
        guard source.width > 0, source.height > 0, target.width > 0 else { return nil }
        let scale = target.width / source.width
        return CGAffineTransform(
            a: scale, b: 0,
            c: 0, d: scale,
            tx: target.minX - scale * source.minX + (scale - 1) * center.x,
            ty: target.minY - scale * source.minY + (scale - 1) * center.y
        )
    }

    /// Where a cover sits in a freshly opened recipe: full width inside the
    /// gallery's bezel, keeping the tile's shape. Nil for a tile with no area.
    static func heroFrame(
        for tile: CGRect,
        containerWidth: CGFloat,
        inset: CGFloat,
        top: CGFloat
    ) -> CGRect? {
        guard tile.width > 0, tile.height > 0 else { return nil }
        let width = max(0, containerWidth - inset * 2)
        return CGRect(x: inset, y: top, width: width, height: width * tile.height / tile.width)
    }

    /// Whether any of the recipe's cover is on screen, so closing can zoom
    /// back into the gallery rather than slide.
    static func showsCover(_ hero: CGRect, in bounds: CGRect) -> Bool {
        let visible = hero.intersection(bounds)
        return !visible.isNull && visible.width > 0 && visible.height > 0
    }

    /// Where a recipe shrinks to when its tile is gone: a small copy of its
    /// cover in the middle of the screen.
    static func standInTile(for hero: CGRect, in bounds: CGRect, scale: CGFloat = 0.3) -> CGRect {
        let size = CGSize(width: hero.width * scale, height: hero.height * scale)
        return CGRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    /// The part of the recipe showing while it opens. Its top and sides
    /// follow `progress`; its bottom follows `bottomProgress`, so the card can
    /// trail behind the cover on its way down.
    static func card(
        from start: CGRect,
        to end: CGRect,
        progress: CGFloat,
        bottomProgress: CGFloat
    ) -> CGRect {
        let minX = lerp(start.minX, end.minX, progress)
        let minY = lerp(start.minY, end.minY, progress)
        let maxX = lerp(start.maxX, end.maxX, progress)
        let maxY = max(minY, lerp(start.maxY, end.maxY, bottomProgress))
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func interpolate(_ start: CGRect, _ end: CGRect, _ progress: CGFloat) -> CGRect {
        CGRect(
            x: lerp(start.minX, end.minX, progress),
            y: lerp(start.minY, end.minY, progress),
            width: lerp(start.width, end.width, progress),
            height: lerp(start.height, end.height, progress)
        )
    }

    private static func lerp(_ start: CGFloat, _ end: CGFloat, _ progress: CGFloat) -> CGFloat {
        start + (end - start) * progress
    }
}

/// A damped spring measured as distance from where it comes to rest,
/// described the way SwiftUI's springs are.
nonisolated struct CoverZoomSpring {
    /// Seconds for one oscillation were the spring undamped.
    let response: Double
    /// 1 settles without overshoot; lower values bounce.
    let dampingRatio: Double

    func displacement(from start: Double, velocity: Double, after time: Double) -> Double {
        let omega = 2 * Double.pi / response
        let decay = exp(-dampingRatio * omega * time)
        guard dampingRatio < 1 else {
            return decay * (start + (velocity + omega * start) * time)
        }
        let dampedOmega = omega * (1 - dampingRatio * dampingRatio).squareRoot()
        let sine = (velocity + dampingRatio * omega * start) / dampedOmega
        return decay * (start * cos(dampedOmega * time) + sine * sin(dampedOmega * time))
    }

    /// Close enough to rest that what's left, under a point on screen, can't
    /// be seen. Waiting for true rest adds a long, invisible tail.
    func isSettled(from start: Double, velocity: Double, after time: Double) -> Bool {
        let step = 1.0 / 120
        let now = displacement(from: start, velocity: velocity, after: time)
        let next = displacement(from: start, velocity: velocity, after: time + step)
        return abs(now) < 0.002 && abs(next - now) / step < 0.05
    }
}
