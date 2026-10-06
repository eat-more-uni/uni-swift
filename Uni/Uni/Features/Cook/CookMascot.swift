import SwiftUI

/// The small mascot beside cook mode's progress bar. It cheers when the cook
/// settles on a later step, pops on later steps while the cheer cools down,
/// and jumps when a timer runs out.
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
                switch cheer.settle(on: session.activeIndex, at: .now) {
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

/// When moving between steps earns a cheer. Scrolling moves the active step
/// many times a second, so only a step the cook settles on counts, and it has
/// to be later than the last one settled on. The full cheer is spaced out;
/// steps in between get a smaller pop.
nonisolated struct StepCheer {
    enum Cheer: Equatable {
        case stepComplete
        case success
    }

    /// How long the active step holds still before it counts as settled.
    static let settleDelay: Duration = .milliseconds(600)
    /// The least time between two full cheers.
    static let cooldown: TimeInterval = 4

    private var settledIndex: Int
    private var lastCheer: Date?

    init(startingAt index: Int) {
        settledIndex = index
    }

    /// Records the step the cook settled on and says how to cheer, if at all.
    mutating func settle(on index: Int, at now: Date) -> Cheer? {
        defer { settledIndex = index }
        guard index > settledIndex else { return nil }
        if let lastCheer, now.timeIntervalSince(lastCheer) < Self.cooldown {
            return .success
        }
        lastCheer = now
        return .stepComplete
    }
}
