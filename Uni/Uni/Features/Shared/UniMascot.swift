import RiveRuntime
import SwiftUI

/// What the mascot does between moments: rests, watches a ring of food go
/// round while something loads, or ponders.
enum UniMascotActivity: Float {
    case idle = 0
    case loading = 1
    case thinking = 2
}

/// A one-shot the mascot plays before going back to its activity. Each
/// names a trigger on the rig's `MascotVM`.
enum UniMascotMoment: String {
    case celebrate, eat, turn, spin, wave, success, stepComplete, timerDone, retry, lookDown
}

/// One request to play a moment. Two requests for the same moment are still
/// two requests, so a screen can play one again.
struct UniMascotCue: Equatable {
    let moment: UniMascotMoment
    private let id = UUID()

    init(_ moment: UniMascotMoment) {
        self.moment = moment
    }
}

/// Which mascots are in view, so one that's always around, like the dock's,
/// can step aside instead of showing up twice.
@Observable
final class UniMascotStage {
    private var mascots: Set<UUID> = []

    /// True while another mascot is in view.
    var isTaken: Bool { !mascots.isEmpty }

    func enter(_ mascot: UUID) {
        mascots.insert(mascot)
    }

    func leave(_ mascot: UUID) {
        mascots.remove(mascot)
    }
}

extension EnvironmentValues {
    /// False while the mascot's screen is kept alive out of sight, like a
    /// dock tab that isn't selected, so it stops drawing.
    @Entry var uniMascotIsOnScreen = true
    @Entry var uniMascotStage: UniMascotStage?
}

/// The Uni mascot, drawn from `uni-mascot.riv`. `size` is the body's width;
/// the drawing spills past it so confetti, crumbs and the food ring don't
/// move the layout. It's decorative, so it ignores touches and VoiceOver.
/// With Reduce Motion it holds still and skips its moments.
struct UniMascot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.uniMascotIsOnScreen) private var isOnScreen
    @Environment(\.uniMascotStage) private var stage
    @State private var rig: UniMascotRig?
    @State private var stageID = UUID()

    let size: CGFloat
    var activity: UniMascotActivity = .idle
    /// Played once when the mascot appears.
    var entrance: UniMascotMoment?
    /// Played each time it changes.
    var cue: UniMascotCue?
    /// Played now and again every few seconds while set, like an alarm.
    var loop: UniMascotMoment?
    /// Whether being in view asks an always-around mascot to step aside.
    var takesStage = true

    /// The artboard is square with the body about a quarter of its width.
    private static let canvasScale: CGFloat = 500 / 128
    private static let loopInterval: Duration = .seconds(3)
    /// Mascots this small look the same at a lower frame rate, so they
    /// redraw less often than the display can.
    private static let smallSize: CGFloat = 48
    private static let smallFramesPerSecond = 30

    var body: some View {
        ZStack {
            rig?.view
        }
        .frame(width: size * Self.canvasScale, height: size * Self.canvasScale)
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            let rig = rig ?? UniMascotRig(
                isAnimated: !reduceMotion,
                framesPerSecond: size <= Self.smallSize ? Self.smallFramesPerSecond : nil
            )
            self.rig = rig
            rig.setActivity(activity)
            rig.setPlaying(isOnScreen)
            updateStage()
            if let entrance {
                rig.play(entrance)
            }
        }
        .onDisappear {
            rig?.setPlaying(false)
            stage?.leave(stageID)
        }
        .onChange(of: activity) { rig?.setActivity(activity) }
        .onChange(of: cue) {
            if let cue {
                rig?.play(cue.moment)
            }
        }
        .onChange(of: isOnScreen) {
            rig?.setPlaying(isOnScreen)
            updateStage()
        }
        .task(id: loop) {
            guard let loop else { return }
            while !Task.isCancelled {
                rig?.play(loop)
                try? await Task.sleep(for: Self.loopInterval)
            }
        }
    }
}

extension UniMascot {
    private func updateStage() {
        guard takesStage else { return }
        if isOnScreen {
            stage?.enter(stageID)
        } else {
            stage?.leave(stageID)
        }
    }
}

/// `uni-mascot.riv`, parsed once: the mascot rig and the launch and import
/// animations that nest it. Missing or unreadable, nothing from it draws.
enum UniRiveFile {
    static let mascot = try? RiveFile(
        name: "uni-mascot",
        extension: ".riv",
        in: .main,
        loadCdn: false,
        customLoader: loadAsset
    )

    /// Text in the file draws in the system font, like the rest of the app,
    /// instead of shipping a font of its own. Images are bound at runtime.
    nonisolated private static func loadAsset(_ asset: RiveFileAsset, _: Data, _ factory: RiveFactory) -> Bool {
        guard let asset = asset as? RiveFontAsset,
              let font = factory.decodeFont(UIFont.systemFont(ofSize: 15, weight: .medium))
        else { return false }
        asset.font(font)
        return true
    }
}

/// One mascot's state machine and the view-model instance that drives it.
@MainActor
private final class UniMascotRig {
    private let rive: RiveViewModel?
    private let isAnimated: Bool
    private let framesPerSecond: Int?
    private var instance: RiveDataBindingViewModel.Instance?

    init(isAnimated: Bool, framesPerSecond: Int?) {
        self.isAnimated = isAnimated
        self.framesPerSecond = framesPerSecond
        guard let file = UniRiveFile.mascot else {
            rive = nil
            return
        }
        let model = RiveModel(riveFile: file)
        rive = RiveViewModel(
            model,
            stateMachineName: "State Machine 1",
            autoPlay: isAnimated,
            artboardName: "animation_orange"
        )
        model.enableAutoBind { [weak self] instance in
            self?.instance = instance
        }
    }

    var view: AnyView? {
        guard let rive else { return nil }
        guard let framesPerSecond else { return rive.view() }
        return AnyView(rive.view().onAppear {
            rive.setPreferredFramesPerSecond(preferredFramesPerSecond: framesPerSecond)
        })
    }

    func setActivity(_ activity: UniMascotActivity) {
        instance?.numberProperty(fromPath: "activity")?.value = isAnimated ? activity.rawValue : 0
    }

    func play(_ moment: UniMascotMoment) {
        guard isAnimated else { return }
        instance?.triggerProperty(fromPath: moment.rawValue)?.trigger()
    }

    func setPlaying(_ isPlaying: Bool) {
        guard isAnimated, let rive else { return }
        if isPlaying {
            rive.play()
        } else {
            rive.pause()
        }
    }
}
