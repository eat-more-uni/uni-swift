import SwiftUI

/// The small mascot beside cook mode's progress bar. It completes each step
/// the cook snaps forward to, pops on each step back, and jumps when a timer
/// runs out.
struct CookMascot: View {
    @State private var cheer: StepCheer
    @State private var cue: UniMascotCue?

    let session: CookSession

    init(session: CookSession) {
        self.session = session
        _cheer = State(initialValue: StepCheer(startingAt: session.activeIndex))
    }

    var body: some View {
        UniMascot(size: 30, cue: cue)
            .task(id: session.activeIndex) {
                try? await Task.sleep(for: StepCheer.settleDelay)
                guard !Task.isCancelled else { return }
                switch cheer.settle(on: session.activeIndex) {
                case .stepComplete: cue = UniMascotCue(.stepComplete)
                case .success: cue = UniMascotCue(.success)
                case nil: break
                }
            }
            .task(id: session.timers.compactMap(\.endsAt)) {
                let now = Date.now
                for end in session.timers.compactMap(\.endsAt).filter({ $0 > now }).sorted() {
                    try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
                    guard !Task.isCancelled else { return }
                    cue = UniMascotCue(.timerDone)
                }
            }
    }
}

/// How the mascot greets each step the cook snaps to. Scrolling moves the
/// active step many times a second, so only a step that holds still counts:
/// a later one completes the step, an earlier one gets a smaller pop.
nonisolated struct StepCheer {
    enum Cheer: Equatable {
        case stepComplete
        case success
    }

    /// How long the active step holds still before it counts as snapped to.
    static let settleDelay: Duration = .milliseconds(300)

    private var settledIndex: Int

    init(startingAt index: Int) {
        settledIndex = index
    }

    /// Records the step the cook snapped to and says how to cheer, if at all.
    mutating func settle(on index: Int) -> Cheer? {
        defer { settledIndex = index }
        if index > settledIndex { return .stepComplete }
        if index < settledIndex { return .success }
        return nil
    }
}
