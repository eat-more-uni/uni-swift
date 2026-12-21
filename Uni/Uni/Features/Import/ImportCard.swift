import RiveRuntime
import SwiftUI

/// The import in progress. Food from the `importBounce` artboard bounces out
/// of a point on the floor, one after another with the mascot among them,
/// while the recipe is read. Once it arrives, the food in the air lands with
/// a burst of confetti, winds up and drops out of the bottom of the screen,
/// so the card fills the height it has to give the fall somewhere to go.
/// However fast the import, two bounces always play first, so the sequence
/// never skips a beat.
struct ImportCard: View {
    @State private var rig: BounceRig?
    @State private var appearedAt = ContinuousClock.now

    let url: String
    /// What the import is doing, read out while it runs.
    var status = "Reading the recipe"
    /// Nil while the import runs.
    let recipeTitle: String?
    /// Called once the food has dropped away, when the recipe should rise.
    let finished: () -> Void

    var body: some View {
        let site = Self.site(of: url)
        let progressLabel = site.isEmpty ? status : "\(status) from \(site)"
        ZStack { rig?.view }
            .frame(maxWidth: BounceRig.artboard.width * 1.4, maxHeight: .infinity)
            .accessibilityElement()
            .accessibilityLabel(recipeTitle.map { "Imported \($0)" } ?? progressLabel)
            .onAppear {
                if rig == nil { rig = BounceRig() }
                appearedAt = .now
            }
            .task(id: recipeTitle) {
                guard recipeTitle != nil, let rig else { return }
                try? await Task.sleep(until: appearedAt + BounceTiming.minimumWait)
                guard !Task.isCancelled else { return }
                await rig.land()
                try? await Task.sleep(for: BounceTiming.drop)
                guard !Task.isCancelled else { return }
                finished()
            }
    }

    /// The link's host without `www.`, the way a gallery card names its
    /// source.
    static func site(of url: String) -> String {
        let host = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines))?.host() ?? url
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// The `importBounce` timelines, which the state machine plays at 60 fps.
nonisolated enum BounceTiming {
    /// `chipOut`, the first food popping up out of the floor.
    static let chipOut = Duration.milliseconds(400)
    /// One `bounce`, 40 frames at 0.8 speed.
    static let bounce = Duration.seconds(50.0 / 60)
    /// The first pop and two bounces, so even an instant import gets its
    /// moment.
    static let minimumWait = chipOut + bounce * 2
    /// The food in the air finishing its bounce and landing, at most.
    static let landing = bounce + .seconds(20.0 / 60)
    /// From touching down until the food is out of sight: a settle, a
    /// wind-up and the fall, frames 20 to 52 of `land`, with a frame or two
    /// to spare. The recipe isn't built until then, so its first layout
    /// can't stall the fall.
    static let drop = Duration.milliseconds(600)
}

/// The `importBounce` state machine and the `BounceVM` instance that feeds
/// it. The artboard starts bouncing as soon as its instance binds. It fits
/// the card's width and doesn't clip, so falling food can leave through the
/// bottom of a card taller than the artboard.
@MainActor
private final class BounceRig {
    static let artboard = CGSize(width: 240, height: 360)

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
            fit: .fitWidth,
            alignment: .center,
            artboardName: "importBounce"
        )
        model.enableAutoBind { [weak self] instance in
            self?.instance = instance
            instance.colorProperty(fromPath: "backdrop")?.value = .clear
            instance.booleanProperty(fromPath: "isWaiting")?.value = true
        }
    }

    var view: AnyView? {
        rive.map { AnyView($0.view()) }
    }

    /// Lands the food in the air for good, with a burst, and returns once
    /// it touches down. The artboard sets `landed` at that frame.
    func land() async {
        instance?.booleanProperty(fromPath: "isDone")?.value = true
        let deadline = ContinuousClock.now + BounceTiming.landing
        while instance?.numberProperty(fromPath: "landed")?.value ?? 0 < 1, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(16))
        }
    }
}
