import SwiftUI

/// The small mascot beside cook mode's progress bar. It cheers when the cook
/// settles on a later step and jumps when a timer runs out.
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
                if cheer.settle(on: session.activeIndex, at: .now) {
                    cue = UniMascotCue(.stepComplete)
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

/// When moving between steps earns a cheer. Scrolling moves the active step
/// many times a second, so only a step the cook settles on counts, it has to
/// be later than the last one settled on, and cheers are spaced out.
nonisolated struct StepCheer {
    /// How long the active step holds still before it counts as settled.
    static let settleDelay: Duration = .milliseconds(600)
    /// The least time between two cheers.
    static let cooldown: TimeInterval = 4

    private var settledIndex: Int
    private var lastCheer: Date?

    init(startingAt index: Int) {
        settledIndex = index
    }

    /// Records the step the cook settled on and says whether to cheer.
    mutating func settle(on index: Int, at now: Date) -> Bool {
        defer { settledIndex = index }
        guard index > settledIndex else { return false }
        if let lastCheer, now.timeIntervalSince(lastCheer) < Self.cooldown {
            return false
        }
        lastCheer = now
        return true
    }
}
