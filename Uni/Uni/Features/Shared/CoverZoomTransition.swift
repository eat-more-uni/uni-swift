import SwiftUI
import UIKit

/// Where a cover zoom starts: one recipe's tile in one gallery. A recipe can
/// show in more than one gallery on the stack, so the gallery is part of it.
struct CoverZoomSource: Hashable {
    let galleryID: UUID
    let recipeID: Recipe.ID
}

/// Where a recipe's cover and summary sit on screen while it is open.
struct CoverZoomDetailLayout {
    var hero: CGRect?
    /// The bottom of the title, source and folders under the cover.
    var cardBottom: CGFloat?
    /// Where the cover's top sits before any scrolling.
    var restingHeroTop: CGFloat?
    /// The page of the method card showing, so the moving copy shows it too.
    var methodPage = RecipeMethodPage.ingredients

    var isScrolledToTop: Bool {
        guard let hero, let restingHeroTop else { return false }
        return hero.minY >= restingHeroTop - 1
    }

    /// How far the page has scrolled up from its top.
    var scrollOffset: CGFloat {
        guard let hero, let restingHeroTop else { return 0 }
        return restingHeroTop - hero.minY
    }
}

extension EnvironmentValues {
    /// Opens a recipe out of its gallery cover. Nil where covers don't zoom.
    @Entry var openRecipeFromCover: ((Recipe, CoverZoomSource) -> Void)? = nil
    /// Closes a recipe that was opened out of its cover.
    @Entry var closeRecipe: (() -> Void)? = nil
}

/// Opens recipes out of their gallery covers as if a camera zoomed in on the
/// cover, and closes them the same way.
///
/// The recipe opens over the gallery rather than being pushed. Pictures of
/// the gallery, taken as the recipe opens and again as it closes, zooms with
/// the cover, along with a still copy of the recipe's page. The real screens
/// are never scaled: UIKit works a scaled view's safe area out from where it
/// sits on screen, so they would re-lay themselves out, and jump, as they
/// zoomed.
@Observable
final class CoverZoomCoordinator {
    enum Motion {
        /// The camera zoom. `tile` in the gallery lands on `hero` in the
        /// recipe, and at the gallery end only `card` of the recipe shows.
        case zoom(tile: CGRect, hero: CGRect, card: CGRect)
        /// Closing with the cover scrolled out of sight.
        case slide
        case fade
    }

    struct Presentation {
        let recipe: Recipe
        let source: CoverZoomSource
        let bounds: CGRect
        /// The picture that moves in place of the gallery.
        var gallery: UIView?
        var galleryFrame: CGRect = .zero
        /// How far the recipe's page has scrolled, so its copy matches.
        var scrollOffset: CGFloat = 0
        var motion: Motion?
        /// Open and still; nothing is moving.
        var isSettled = false
    }

    enum Timing {
        static let open = CoverZoomSpring(response: 0.42, dampingRatio: 1)
        /// The card's bottom trails the cover on the way down.
        static let openBottom = CoverZoomSpring(response: 0.48, dampingRatio: 1)
        static let close = CoverZoomSpring(response: 0.42, dampingRatio: 1)
    }

    private(set) var presentation: Presentation?
    /// 0 shows the gallery; 1 shows the recipe.
    private(set) var progress: CGFloat = 0
    /// Where the bottom of the recipe's card has got to, on the same scale.
    private(set) var bottomProgress: CGFloat = 0

    /// The recipe whose floating controls wait while it moves.
    var movingRecipeID: Recipe.ID? {
        guard let presentation, !presentation.isSettled else { return nil }
        return presentation.recipe.id
    }

    @ObservationIgnored var dock: UniDockOverride?
    @ObservationIgnored fileprivate var tileFrames: [CoverZoomSource: CGRect] = [:]
    @ObservationIgnored private var detailLayouts: [Recipe.ID: CoverZoomDetailLayout] = [:]
    @ObservationIgnored private var deletedRecipeIDs: Set<Recipe.ID> = []
    /// False while something is pushed over the open recipe.
    @ObservationIgnored private var detailIsOnTop = true
    @ObservationIgnored private var run: SpringRun?
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private weak var galleryView: UIView?
    @ObservationIgnored private lazy var gestures = CoverZoomGestures(coordinator: self)

    private struct SpringRun {
        let target: CGFloat
        let start: CGFloat
        let bottomStart: CGFloat
        let velocity: CGFloat
        let spring: CoverZoomSpring
        let bottomSpring: CoverZoomSpring
        let startTime: CFTimeInterval
    }

    // MARK: Opening and closing

    func open(_ recipe: Recipe, from source: CoverZoomSource) {
        guard presentation == nil else { return }
        let bounds = galleryView?.window?.bounds ?? galleryView?.bounds ?? .zero
        var presentation = Presentation(recipe: recipe, source: source, bounds: bounds)
        (presentation.gallery, presentation.galleryFrame) = galleryPicture()
        self.presentation = presentation
        progress = 0
        bottomProgress = 0
        detailLayouts[recipe.id] = nil
        detailIsOnTop = true
        if let window = galleryView?.window { gestures.install(on: window) }
        setDockHidden(true)

        // The recipe lays itself out, and reports where its cover and summary
        // sit, underneath the gallery's picture; wait a turn for that.
        DispatchQueue.main.async { [self] in
            guard self.presentation?.source == source else { return }
            let motion = openingMotion()
            self.presentation?.motion = motion
            animate(to: 1, velocity: 0)
        }
    }

    /// Closes the open recipe, zooming it back into its tile.
    func close() {
        guard presentation?.isSettled == true else { return }
        beginClosing()
        animate(to: 0, velocity: 0)
    }

    func updateDetailLayout(for recipeID: Recipe.ID, _ update: (inout CoverZoomDetailLayout) -> Void) {
        update(&detailLayouts[recipeID, default: CoverZoomDetailLayout()])
    }

    func detailLayout(for recipeID: Recipe.ID) -> CoverZoomDetailLayout? {
        detailLayouts[recipeID]
    }

    func methodPage(for recipeID: Recipe.ID) -> RecipeMethodPage {
        detailLayouts[recipeID]?.methodPage ?? .ingredients
    }

    func setDetailOnTop(_ isOnTop: Bool, for recipeID: Recipe.ID) {
        guard presentation?.recipe.id == recipeID else { return }
        detailIsOnTop = isOnTop
    }

    /// A deleted recipe has no tile to return to, so it shrinks away instead.
    func recipeWasDeleted(_ recipeID: Recipe.ID) {
        deletedRecipeIDs.insert(recipeID)
    }

    fileprivate func attach(gallery view: UIView) {
        galleryView = view
    }

    /// A still of the gallery as the screen last showed it, and where it sits
    /// in the window.
    private func galleryPicture() -> (UIView?, CGRect) {
        guard let galleryView else { return (nil, .zero) }
        return (
            galleryView.snapshotView(afterScreenUpdates: false),
            galleryView.convert(galleryView.bounds, to: nil)
        )
    }

    private func beginClosing() {
        guard var presentation else { return }
        (presentation.gallery, presentation.galleryFrame) = galleryPicture()
        presentation.scrollOffset = detailLayouts[presentation.recipe.id]?.scrollOffset ?? 0
        presentation.motion = closingMotion(for: presentation)
        presentation.isSettled = false
        self.presentation = presentation
        setDockHidden(false)
    }

    private func openingMotion() -> Motion {
        guard !UIAccessibility.isReduceMotionEnabled,
              let presentation,
              let tile = tileFrames[presentation.source]
        else { return .fade }
        let layout = detailLayouts[presentation.recipe.id]
        let top = (galleryView?.window?.safeAreaInsets.top ?? 0) + RecipeDetailMetrics.heroTopMargin
        guard let hero = layout?.hero ?? CoverZoomGeometry.heroFrame(
            for: tile,
            containerWidth: presentation.bounds.width,
            inset: GalleryLayoutMetrics.bezel,
            top: top
        ) else { return .fade }
        let cardBottom = layout?.cardBottom ?? hero.maxY + RecipeDetailMetrics.estimatedSummaryHeight
        return .zoom(tile: tile, hero: hero, card: card(hero: hero, bottom: cardBottom))
    }

    private func closingMotion(for presentation: Presentation) -> Motion {
        guard !UIAccessibility.isReduceMotionEnabled else { return .fade }
        guard let layout = detailLayouts[presentation.recipe.id],
              let hero = layout.hero,
              CoverZoomGeometry.showsCover(hero, in: presentation.bounds)
        else { return .slide }
        let tile = deletedRecipeIDs.contains(presentation.recipe.id) ? nil : tileFrames[presentation.source]
        return .zoom(
            tile: tile ?? CoverZoomGeometry.standInTile(for: hero, in: presentation.bounds),
            hero: hero,
            card: card(hero: hero, bottom: layout.cardBottom ?? hero.maxY)
        )
    }

    private func card(hero: CGRect, bottom: CGFloat) -> CGRect {
        CGRect(x: hero.minX, y: hero.minY, width: hero.width, height: max(hero.height, bottom - hero.minY))
    }

    /// The dock drops as the recipe opens and rises as it starts to close.
    private func setDockHidden(_ isHidden: Bool) {
        guard let dock else { return }
        let animation: Animation = UIAccessibility.isReduceMotionEnabled
            ? .easeOut(duration: 0.2)
            : .smooth(duration: 0.35)
        withAnimation(animation) {
            if isHidden {
                dock.hide(for: ObjectIdentifier(self))
            } else {
                dock.show(for: ObjectIdentifier(self))
            }
        }
    }

    // MARK: Interactive closing

    fileprivate func canClose(pullingDown: Bool, velocity: CGPoint) -> Bool {
        guard let presentation, presentation.isSettled, detailIsOnTop else { return false }
        guard pullingDown else { return true }
        return velocity.y > abs(velocity.x) && detailLayouts[presentation.recipe.id]?.isScrolledToTop == true
    }

    fileprivate func beginInteractiveClose() {
        beginClosing()
    }

    /// `fraction` runs from 0, fully open, to 1, fully closed.
    fileprivate func updateInteractiveClose(fraction: CGFloat) {
        guard presentation != nil, run == nil else { return }
        progress = 1 - min(1, max(0, fraction))
        bottomProgress = progress
    }

    /// `velocity` is in fractions of the whole close per second.
    fileprivate func endInteractiveClose(finishing: Bool, velocity: CGFloat) {
        guard presentation != nil, run == nil else { return }
        if finishing {
            animate(to: 0, velocity: -velocity)
        } else {
            setDockHidden(true)
            animate(to: 1, velocity: -velocity)
        }
    }

    // MARK: Springs

    private func animate(to target: CGFloat, velocity: CGFloat) {
        let opens = target == 1 && progress == 0
        run = SpringRun(
            target: target,
            start: progress,
            bottomStart: bottomProgress,
            velocity: velocity,
            spring: opens ? Timing.open : Timing.close,
            bottomSpring: opens ? Timing.openBottom : Timing.close,
            startTime: CACurrentMediaTime()
        )
        displayLink?.invalidate()
        let callback = DisplayLinkTarget { [weak self] link in self?.step(link) }
        let link = CADisplayLink(target: callback, selector: #selector(DisplayLinkTarget.tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func step(_ link: CADisplayLink) {
        guard let run else { return }
        let time = link.targetTimestamp - run.startTime
        let offset = Double(run.start - run.target)
        let bottomOffset = Double(run.bottomStart - run.target)
        let velocity = Double(run.velocity)

        let settled = run.spring.isSettled(from: offset, velocity: velocity, after: time)
            && run.bottomSpring.isSettled(from: bottomOffset, velocity: velocity, after: time)
        guard !settled else {
            finish(at: run.target)
            return
        }
        progress = run.target + CGFloat(run.spring.displacement(from: offset, velocity: velocity, after: time))
        bottomProgress = run.target
            + CGFloat(run.bottomSpring.displacement(from: bottomOffset, velocity: velocity, after: time))
    }

    private func finish(at target: CGFloat) {
        displayLink?.invalidate()
        displayLink = nil
        run = nil
        progress = target
        bottomProgress = target

        if target == 0 {
            if let recipeID = presentation?.recipe.id {
                deletedRecipeIDs.remove(recipeID)
                detailLayouts[recipeID] = nil
            }
            presentation = nil
        } else {
            presentation?.gallery = nil
            presentation?.isSettled = true
        }
    }
}

/// Lets a CADisplayLink call back into a class that isn't an NSObject.
private final class DisplayLinkTarget: NSObject {
    private let action: (CADisplayLink) -> Void

    init(_ action: @escaping (CADisplayLink) -> Void) {
        self.action = action
    }

    @objc func tick(_ link: CADisplayLink) {
        action(link)
    }
}

// MARK: - Views

extension View {
    /// Lets recipes in this navigation stack open out of their gallery
    /// covers, over the stack. Pair it with `coverZoomGallery` on the
    /// stack's root screen.
    func coverZoomStage(_ coordinator: CoverZoomCoordinator, store: RecipeStore) -> some View {
        self
            .accessibilityHidden(coordinator.presentation != nil)
            .overlay { CoverZoomStage(coordinator: coordinator, store: store) }
            .environment(coordinator)
            .environment(\.openRecipeFromCover) { recipe, source in
                coordinator.open(recipe, from: source)
            }
    }

    /// Marks the navigation stack this root screen sits in as the gallery
    /// that zooms around an opening recipe.
    func coverZoomGallery(_ coordinator: CoverZoomCoordinator) -> some View {
        background(CoverZoomAttachment { coordinator.attach(gallery: $0) }.frame(width: 0, height: 0))
    }

    /// Reports this cover's frame so its recipe can zoom out of it and back.
    func coverZoomSource(_ source: CoverZoomSource?) -> some View {
        modifier(CoverZoomSourceFrame(source: source))
    }
}

private struct CoverZoomSourceFrame: ViewModifier {
    @Environment(CoverZoomCoordinator.self) private var coordinator: CoverZoomCoordinator?
    let source: CoverZoomSource?

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            guard let source else { return }
            coordinator?.tileFrames[source] = frame
        }
    }
}

/// The open recipe. While it moves, a still copy of its page stands in for
/// it, inside the picture of the gallery.
private struct CoverZoomStage: View {
    let coordinator: CoverZoomCoordinator
    let store: RecipeStore

    private let dim: CGFloat = 0.18
    private let slideDim: CGFloat = 0.1
    /// How much of the way open the recipe is by the time it fully fades in.
    private let fadeSpan: CGFloat = 0.25
    /// How far the gallery trails behind a sliding recipe.
    private let slideParallax: CGFloat = 0.3

    var body: some View {
        if let presentation = coordinator.presentation {
            ZStack(alignment: .topLeading) {
                NavigationStack {
                    RecipeDetailView(store: store, recipe: presentation.recipe)
                }
                .environment(\.closeRecipe) { coordinator.close() }
                .allowsHitTesting(presentation.isSettled)

                if !presentation.isSettled {
                    UniColor.canvas
                    if let gallery = presentation.gallery {
                        CoverZoomSnapshot(view: gallery)
                            .frame(width: presentation.galleryFrame.width, height: presentation.galleryFrame.height)
                            .transformEffect(galleryTransform(presentation))
                            .offset(x: presentation.galleryFrame.minX, y: presentation.galleryFrame.minY)
                    }
                    Color.black.opacity(dimOpacity(presentation))

                    movingPage(presentation)
                        .mask(alignment: .topLeading) { cardMask(presentation) }
                        .transformEffect(detailTransform(presentation))
                        .opacity(detailOpacity(presentation))
                }
            }
            .ignoresSafeArea()
        }
    }

    /// The still copy of the recipe's page, showing what the page shows:
    /// the recipe in full once it has loaded, a skeleton until then.
    private func movingPage(_ presentation: CoverZoomCoordinator.Presentation) -> some View {
        let loaded = store.cachedRecipe(id: presentation.recipe.id)
        return CoverZoomPageCopy(
            recipe: loaded ?? presentation.recipe,
            store: store,
            showsDetails: loaded != nil,
            methodPage: coordinator.methodPage(for: presentation.recipe.id),
            scrollOffset: presentation.scrollOffset
        )
        .frame(width: presentation.bounds.width, height: presentation.bounds.height, alignment: .top)
        .background(UniColor.canvas)
    }

    private var shown: CGFloat { min(1, max(0, coordinator.progress)) }

    private func galleryTransform(_ presentation: CoverZoomCoordinator.Presentation) -> CGAffineTransform {
        switch presentation.motion {
        case let .zoom(tile, hero, _):
            let lens = CoverZoomGeometry.interpolate(tile, hero, coordinator.progress)
            let origin = presentation.galleryFrame.origin
            return CoverZoomGeometry.transform(mapping: tile, onto: lens, around: origin) ?? .identity
        case .slide:
            return CGAffineTransform(
                translationX: -slideParallax * presentation.bounds.width * coordinator.progress,
                y: 0
            )
        case .fade, nil:
            return .identity
        }
    }

    private func detailTransform(_ presentation: CoverZoomCoordinator.Presentation) -> CGAffineTransform {
        switch presentation.motion {
        case let .zoom(tile, hero, _):
            let lens = CoverZoomGeometry.interpolate(tile, hero, coordinator.progress)
            return CoverZoomGeometry.transform(mapping: hero, onto: lens, around: .zero) ?? .identity
        case .slide:
            return CGAffineTransform(translationX: (1 - coordinator.progress) * presentation.bounds.width, y: 0)
        case .fade, nil:
            return .identity
        }
    }

    private func dimOpacity(_ presentation: CoverZoomCoordinator.Presentation) -> CGFloat {
        switch presentation.motion {
        case .zoom: dim * shown
        case .slide: slideDim * shown
        case .fade, nil: 0
        }
    }

    private func detailOpacity(_ presentation: CoverZoomCoordinator.Presentation) -> CGFloat {
        switch presentation.motion {
        case .zoom: min(1, max(0, coordinator.progress / fadeSpan))
        case .slide: 1
        case .fade: shown
        case nil: 0
        }
    }

    /// The part of the recipe's page showing, in the page's own space.
    private func cardMask(_ presentation: CoverZoomCoordinator.Presentation) -> some View {
        var visible = presentation.bounds
        var radius: CGFloat = 0
        if case let .zoom(tile, hero, card) = presentation.motion {
            visible = CoverZoomGeometry.card(
                from: card,
                to: presentation.bounds,
                progress: coordinator.progress,
                bottomProgress: coordinator.bottomProgress
            )
            let lens = CoverZoomGeometry.interpolate(tile, hero, coordinator.progress)
            let scale = max(lens.width / hero.width, 0.01)
            radius = max(0, min(UniRadius.md / scale, visible.width / 2, visible.height / 2))
        }
        return RoundedRectangle(cornerRadius: radius)
            .frame(width: visible.width, height: visible.height)
            .offset(x: visible.minX, y: visible.minY)
    }
}

/// The still copy of a recipe's page that moves in its place, shifted to
/// where the page had scrolled.
struct CoverZoomPageCopy: View {
    let recipe: Recipe
    let store: RecipeStore
    let showsDetails: Bool
    let methodPage: RecipeMethodPage
    let scrollOffset: CGFloat

    var body: some View {
        RecipeDetailContent(
            recipe: recipe,
            store: store,
            showsDetails: showsDetails,
            methodPage: .constant(methodPage),
            scrollsFolders: false
        )
        // Lays out at its natural height, as the scroll view lets the page,
        // and is clipped rather than squeezed to the screen.
        .fixedSize(horizontal: false, vertical: true)
        .offset(y: -scrollOffset)
    }
}

/// Shows a picture taken with `snapshotView(afterScreenUpdates:)`.
private struct CoverZoomSnapshot: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView {
        UIView()
    }

    func updateUIView(_ container: UIView, context: Context) {
        guard view.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        view.frame = container.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(view)
    }
}

/// Hands over the view of the navigation stack it sits in, which is what
/// pictures are taken of.
private struct CoverZoomAttachment: UIViewControllerRepresentable {
    let attach: (UIView) -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller(attach: attach)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.attach = attach
        controller.attachIfPossible()
    }

    final class Controller: UIViewController {
        var attach: (UIView) -> Void

        init(attach: @escaping (UIView) -> Void) {
            self.attach = attach
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            attachIfPossible()
        }

        func attachIfPossible() {
            guard let view = navigationController?.view else { return }
            attach(view)
        }
    }
}

/// Closes an open recipe with a swipe from the left edge, or a pull down
/// while it is scrolled to the top.
private final class CoverZoomGestures: NSObject, UIGestureRecognizerDelegate {
    unowned let coordinator: CoverZoomCoordinator
    private let edgeSwipe = UIScreenEdgePanGestureRecognizer()
    private let pullDown = UIPanGestureRecognizer()

    /// How far, as a fraction of the screen's height, a pull travels to
    /// close the recipe fully.
    private let pullTravel: CGFloat = 0.5

    init(coordinator: CoverZoomCoordinator) {
        self.coordinator = coordinator
        super.init()
        edgeSwipe.edges = .left
        for recognizer in [edgeSwipe, pullDown] {
            recognizer.addTarget(self, action: #selector(handle(_:)))
            recognizer.delegate = self
        }
    }

    func install(on window: UIWindow) {
        guard edgeSwipe.view !== window else { return }
        window.addGestureRecognizer(edgeSwipe)
        window.addGestureRecognizer(pullDown)
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
        return coordinator.canClose(
            pullingDown: pan === pullDown,
            velocity: pan.velocity(in: pan.view)
        )
    }

    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        recognizer === pullDown
    }

    @objc private func handle(_ pan: UIPanGestureRecognizer) {
        guard let view = pan.view else { return }
        let isPull = pan === pullDown
        let travel = isPull ? view.bounds.height * pullTravel : view.bounds.width
        let translation = pan.translation(in: view)
        let velocity = pan.velocity(in: view)
        let fraction = (isPull ? translation.y : translation.x) / travel
        let speed = (isPull ? velocity.y : velocity.x) / travel

        switch pan.state {
        case .began:
            if isPull { stopScrolling(in: view) }
            coordinator.beginInteractiveClose()
        case .changed:
            coordinator.updateInteractiveClose(fraction: fraction)
        case .ended:
            let finishing = speed > 1 || (fraction > 0.3 && speed > -0.4)
            coordinator.endInteractiveClose(finishing: finishing, velocity: speed)
        case .cancelled, .failed:
            coordinator.endInteractiveClose(finishing: false, velocity: 0)
        default:
            break
        }
    }

    /// Takes the pull away from the recipe's scroll view so it doesn't
    /// stretch while the recipe closes.
    private func stopScrolling(in root: UIView) {
        var views = [root]
        while let view = views.popLast() {
            if let scrollView = view as? UIScrollView, scrollView.panGestureRecognizer.state != .possible {
                scrollView.panGestureRecognizer.isEnabled = false
                scrollView.panGestureRecognizer.isEnabled = true
            }
            views.append(contentsOf: view.subviews)
        }
    }
}

