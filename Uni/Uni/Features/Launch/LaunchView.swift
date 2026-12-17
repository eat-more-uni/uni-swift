import RiveRuntime
import SwiftUI

extension EnvironmentValues {
    /// True while the launch animation covers the app. Auth's mascot hides
    /// under it and skips its own wave, because the launch mascot waves and
    /// then lands where it sits.
    @Entry var isLaunching = false
}

/// The frame, in global space, of the mascot the launch hands off to. Nil
/// when no screen shows one, as in Kitchen.
struct LaunchMascotFrameKey: PreferenceKey {
    static let defaultValue: CGRect? = nil

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = value ?? nextValue()
    }
}

extension View {
    /// Marks this mascot as where the launch animation's mascot lands.
    func launchMascotTarget() -> some View {
        modifier(LaunchMascotTarget())
    }
}

/// Reports its frame only while the launch covers the app, so the
/// preference stops costing layout passes once the launch is gone.
private struct LaunchMascotTarget: ViewModifier {
    @Environment(\.isLaunching) private var isLaunching

    func body(content: Content) -> some View {
        content.background {
            if isLaunching {
                GeometryReader { proxy in
                    Color.clear.preference(key: LaunchMascotFrameKey.self, value: proxy.frame(in: .global))
                }
            }
        }
    }
}

/// Covers the app on a cold start with the `launch` artboard: the wordmark
/// writes itself, the view dives into the i's dot, and the dot pops into the
/// mascot. Partway through the wave, the canvas fades to reveal the screen
/// beneath and the mascot glides onto `target`, or, with no target, shrinks
/// away. Once the wave ends, the screen's own mascot takes over. A tap while
/// the wordmark writes jumps ahead to the dot. If the app isn't ready when
/// the wave is due, the mascot holds in the center, loading, until it is.
/// The animation waits on its first frame until the screen beneath has
/// built, since that first build stalls the main thread and would freeze
/// the writing partway.
struct LaunchCover: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var rig: LaunchRig?
    @State private var isRevealing = false
    @State private var startedAt = Date.now
    @State private var hasStarted = false
    /// `isReady`, kept where the start task can see it change.
    @State private var screenIsReady = false
    @State private var hasSkipped = false
    @State private var isDue = false
    @State private var hasHeldTooLong = false

    /// Whether the screen beneath is settled, so the reveal can show it.
    let isReady: Bool
    let target: CGRect?
    let finish: () -> Void

    private static let reveal = Animation.spring(response: 0.6, dampingFraction: 0.85)

    var body: some View {
        GeometryReader { proxy in
            let bounds = proxy.frame(in: .global)
            let mascot = LaunchLayout.mascotFrame(in: bounds)
            ZStack {
                UniColor.canvas
                    .opacity(isRevealing ? 0 : 1)
                rig?.view
                    .scaleEffect(revealScale(from: mascot), anchor: anchor(of: mascot, in: bounds))
                    .offset(revealOffset(from: mascot))
                    .opacity(isRevealing && target == nil ? 0 : 1)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { skip() }
        // Once revealed, taps reach the screen beneath while the wave ends.
        .allowsHitTesting(!isRevealing)
        .accessibilityHidden(true)
        .onAppear {
            let rig = rig ?? LaunchRig()
            self.rig = rig
            rig.setInk(ink)
        }
        .onChange(of: isReady, initial: true) { screenIsReady = isReady }
        .task { await start() }
        .onChange(of: colorScheme) { rig?.setInk(ink) }
        // A skip restarts the countdown from the dot.
        .task(id: [hasStarted, hasSkipped]) {
            guard hasStarted else { return }
            try? await Task.sleep(
                for: (hasSkipped ? LaunchLayout.revealDelayFromDot : LaunchLayout.revealDelay) + LaunchLayout.waveHold
            )
            guard !Task.isCancelled else { return }
            isDue = true
            try? await Task.sleep(for: LaunchLayout.maxHold)
            guard !Task.isCancelled else { return }
            hasHeldTooLong = true
        }
        .onChange(of: isDue) {
            if isDue, !isReady { rig?.setLoading(true) }
        }
        .onChange(of: canReveal) {
            if canReveal { reveal() }
        }
    }

    /// Plays once the screen beneath is ready and the main thread has run a
    /// few frames on time, so its first layout is done; or once a slow
    /// session check has kept the cover still long enough.
    private func start() async {
        let deadline = ContinuousClock.now + LaunchLayout.maxStartWait
        var framesOnTime = 0
        while framesOnTime < LaunchLayout.calmFrames, ContinuousClock.now < deadline {
            let asked = ContinuousClock.now
            try? await Task.sleep(for: .milliseconds(16))
            let isOnTime = ContinuousClock.now - asked < .milliseconds(40)
            framesOnTime = screenIsReady && isOnTime ? framesOnTime + 1 : 0
        }
        guard !Task.isCancelled else { return }
        rig?.play()
        startedAt = .now
        hasStarted = true
    }

    private var canReveal: Bool {
        isDue && (isReady || hasHeldTooLong)
    }

    /// Fades the canvas and moves the mascot onto its target. On time, the
    /// mascot is mid-wave and the cover stays until the wave ends; after a
    /// hold, it only waits for the move.
    private func reveal() {
        guard !isRevealing else { return }
        let wasHeld = rig?.isLoading ?? false
        rig?.setLoading(false)
        withAnimation(Self.reveal) { isRevealing = true }
        Task {
            try? await Task.sleep(for: wasHeld ? LaunchLayout.moveDuration : LaunchLayout.waveRemainder)
            finish()
        }
    }

    private var ink: UIColor {
        UIColor(UniColor.ink1).resolvedColor(
            with: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        )
    }

    private func skip() {
        guard hasStarted, !hasSkipped, Date.now.timeIntervalSince(startedAt) < LaunchLayout.writeSeconds else { return }
        rig?.skipToDot()
        hasSkipped = true
    }

    private func revealScale(from mascot: CGRect) -> CGFloat {
        guard isRevealing else { return 1 }
        guard let target else { return 0.6 }
        return target.width / mascot.width
    }

    private func revealOffset(from mascot: CGRect) -> CGSize {
        guard isRevealing, let target else { return .zero }
        return CGSize(width: target.midX - mascot.midX, height: target.midY - mascot.midY)
    }

    private func anchor(of mascot: CGRect, in bounds: CGRect) -> UnitPoint {
        UnitPoint(
            x: (mascot.midX - bounds.minX) / bounds.width,
            y: (mascot.midY - bounds.minY) / bounds.height
        )
    }
}

/// Where the `launch` artboard puts the mascot, and when it waves.
nonisolated enum LaunchLayout {
    static let artboard = CGSize(width: 390, height: 844)
    /// The mascot's center and body width, in artboard points, once it has
    /// popped in.
    static let mascotCenter = CGPoint(x: 195, y: 400)
    static let mascotWidth: CGFloat = 96

    private static let framesPerSecond = 60.0
    /// The `write` timeline's length.
    private static let writeFrames = 66.0
    /// The frame of `pop` that fires the rig's wave.
    private static let waveFrame = 64.0

    static let writeSeconds = writeFrames / framesPerSecond
    /// From the first frame until the wave starts.
    static let revealDelay = Duration.seconds((writeFrames + waveFrame) / framesPerSecond)
    /// From a skip to the dot until the wave starts.
    static let revealDelayFromDot = Duration.seconds(waveFrame / framesPerSecond)
    /// The rig's `wave` timeline.
    static let waveDuration = Duration.seconds(1.2)
    /// How long the mascot waves in the center before the app fades in.
    static let waveHold = Duration.milliseconds(700)
    /// The rest of the wave once the reveal starts, but never less than the
    /// move onto the target.
    static let waveRemainder = max(waveDuration - waveHold, moveDuration)
    /// How long the mascot takes to settle onto its target.
    static let moveDuration = Duration.milliseconds(600)
    /// The longest the mascot holds for an app that isn't ready.
    static let maxHold = Duration.seconds(3)
    /// The longest the first frame waits for the screen beneath.
    static let maxStartWait = Duration.milliseconds(800)
    /// Frames the main thread must keep up with before the animation plays.
    static let calmFrames = 4

    /// The mascot's frame once the artboard is fitted, centered, into
    /// `bounds`.
    static func mascotFrame(in bounds: CGRect) -> CGRect {
        let scale = min(bounds.width / artboard.width, bounds.height / artboard.height)
        let origin = CGPoint(
            x: bounds.midX - artboard.width * scale / 2,
            y: bounds.midY - artboard.height * scale / 2
        )
        let side = mascotWidth * scale
        return CGRect(
            x: origin.x + mascotCenter.x * scale - side / 2,
            y: origin.y + mascotCenter.y * scale - side / 2,
            width: side,
            height: side
        )
    }
}

/// The launch artboard's state machine and the `LaunchVM` instance that
/// configures it.
@MainActor
private final class LaunchRig {
    private let rive: RiveViewModel?
    private var instance: RiveDataBindingViewModel.Instance?

    init() {
        guard let file = UniRiveFile.mascot else {
            rive = nil
            return
        }
        let model = RiveModel(riveFile: file)
        rive = RiveViewModel(
            model,
            stateMachineName: "State Machine 1",
            fit: .contain,
            alignment: .center,
            autoPlay: false,
            artboardName: "launch"
        )
        model.enableAutoBind { [weak self] instance in
            self?.instance = instance
        }
    }

    /// Capped at 60 fps: the artboard fills the screen, so redrawing it at
    /// ProMotion's 120 fps doubles the GPU work for no visible gain.
    var view: AnyView? {
        rive.map { rive in
            AnyView(rive.view().onAppear {
                rive.setPreferredFramesPerSecond(preferredFramesPerSecond: Self.framesPerSecond)
            })
        }
    }

    private static let framesPerSecond = 60

    func play() {
        rive?.play()
    }

    func setInk(_ color: UIColor) {
        instance?.colorProperty(fromPath: "ink")?.value = color
    }

    private(set) var isLoading = false

    /// Shows the mascot's loading ring while the app finishes starting.
    func setLoading(_ isLoading: Bool) {
        self.isLoading = isLoading
        instance?.numberProperty(fromPath: "mascot/activity")?.value = isLoading ? 1 : 0
    }

    /// Ends the writing and starts at the dot.
    func skipToDot() {
        instance?.booleanProperty(fromPath: "startAtDot")?.value = true
    }
}
