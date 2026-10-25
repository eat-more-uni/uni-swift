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
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: LaunchMascotFrameKey.self, value: proxy.frame(in: .global))
            }
        }
    }
}

/// Covers the app on a cold start with the `launch` artboard: the wordmark
/// writes itself, the view dives into the i's dot, and the dot pops into the
/// mascot, which waves. Then the mascot moves onto `target` while the canvas
/// fades to reveal the screen beneath, or, with no target, shrinks away.
struct LaunchCover: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var rig: LaunchRig?
    @State private var isLeaving = false

    /// Skips the writing and starts at the dot, for launches after the first.
    let startsAtDot: Bool
    let target: CGRect?
    let finish: () -> Void

    private static let leave = Animation.spring(response: 0.5, dampingFraction: 0.85)
    private static let leaveDuration: Duration = .milliseconds(500)

    var body: some View {
        GeometryReader { proxy in
            let bounds = proxy.frame(in: .global)
            let mascot = LaunchLayout.mascotFrame(in: bounds)
            ZStack {
                UniColor.canvas
                    .opacity(isLeaving ? 0 : 1)
                rig?.view
                    .scaleEffect(leavingScale(from: mascot), anchor: anchor(of: mascot, in: bounds))
                    .offset(leavingOffset(from: mascot))
                    .opacity(isLeaving && target == nil ? 0 : 1)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { leave() }
        .accessibilityHidden(true)
        .onAppear {
            let rig = rig ?? LaunchRig(startsAtDot: startsAtDot)
            self.rig = rig
            rig.setInk(ink)
            rig.play()
        }
        .onChange(of: colorScheme) { rig?.setInk(ink) }
        .task {
            try? await Task.sleep(for: LaunchLayout.handOffDelay(startsAtDot: startsAtDot))
            leave()
        }
    }

    private var ink: UIColor {
        UIColor(UniColor.ink1).resolvedColor(
            with: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        )
    }

    private func leave() {
        guard !isLeaving else { return }
        withAnimation(Self.leave) { isLeaving = true }
        Task {
            try? await Task.sleep(for: Self.leaveDuration)
            finish()
        }
    }

    private func leavingScale(from mascot: CGRect) -> CGFloat {
        guard isLeaving else { return 1 }
        guard let target else { return 0.6 }
        return target.width / mascot.width
    }

    private func leavingOffset(from mascot: CGRect) -> CGSize {
        guard isLeaving, let target else { return .zero }
        return CGSize(width: target.midX - mascot.midX, height: target.midY - mascot.midY)
    }

    private func anchor(of mascot: CGRect, in bounds: CGRect) -> UnitPoint {
        UnitPoint(
            x: (mascot.midX - bounds.minX) / bounds.width,
            y: (mascot.midY - bounds.minY) / bounds.height
        )
    }
}

/// Where the `launch` artboard puts the mascot, and when it's done waving.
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
    /// How long after the wave starts the hand-off begins, a little before
    /// the wave settles so the mascot is still moving as it lands.
    private static let waveLead = 0.9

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

    static func handOffDelay(startsAtDot: Bool) -> Duration {
        let frames = (startsAtDot ? 0 : writeFrames) + waveFrame
        return .seconds(frames / framesPerSecond + waveLead)
    }
}

/// The launch artboard's state machine and the `LaunchVM` instance that
/// configures it.
@MainActor
private final class LaunchRig {
    private let rive: RiveViewModel?
    private var instance: RiveDataBindingViewModel.Instance?

    init(startsAtDot: Bool) {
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
            instance.booleanProperty(fromPath: "startAtDot")?.value = startsAtDot
        }
    }

    var view: AnyView? {
        rive.map { AnyView($0.view()) }
    }

    func setInk(_ color: UIColor) {
        instance?.colorProperty(fromPath: "ink")?.value = color
    }

    func play() {
        rive?.play()
    }
}
