import SwiftUI

/// A running timer under the step it came from: a ring draining as the time
/// ticks down, the time left, and pause and stop. When it's done it rings
/// until it's dismissed.
struct CookTimerCard: View {
    let timer: CookTimer
    let isSilent: Bool
    let pause: () -> Void
    let resume: () -> Void
    let stop: () -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: timer.isPaused)) { context in
            let remaining = timer.remaining(at: context.date)
            let isDone = remaining <= 0
            HStack(spacing: UniSpace.s4) {
                CookTimerRing(fraction: timer.duration > 0 ? remaining / timer.duration : 0, isDone: isDone)
                    .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 2) {
                    Text(isDone ? "Done" : CookTimerClock.text(remaining))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isDone ? UniColor.terracottaInk : UniColor.ink1)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(UniMotion.standard, value: Int(remaining.rounded(.up)))
                    Text(caption(isDone: isDone))
                        .uniText(UniFont.meta)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !isDone {
                    UniFloatingButton(
                        timer.isPaused ? "Resume timer" : "Pause timer",
                        systemImage: timer.isPaused ? "play.fill" : "pause.fill",
                        filled: true,
                        action: timer.isPaused ? resume : pause
                    )
                }
                UniFloatingButton(isDone ? "Dismiss timer" : "Stop timer", systemImage: "xmark", action: stop)
            }
            .padding(UniSpace.s4)
            .background(UniColor.popover, in: RoundedRectangle(cornerRadius: UniRadius.lg))
            .overlay {
                RoundedRectangle(cornerRadius: UniRadius.lg)
                    .strokeBorder(isDone ? UniColor.terracotta : UniColor.hairline, lineWidth: isDone ? 2 : 0.5)
            }
            .uniShadow(.pop)
            .sensoryFeedback(.success, trigger: isDone) { _, done in done }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(isDone ? "\(timer.label) timer done" : "\(timer.label) timer, \(CookTimerClock.spoken(remaining)) left")
        }
    }

    private func caption(isDone: Bool) -> String {
        if isSilent { return "Alerts are off, so this rings only in Uni" }
        if isDone { return "\(timer.label) is up" }
        return timer.isPaused ? "Paused · \(timer.label)" : timer.label
    }
}

/// A ring that drains as a timer runs down, and fills solid when it's done.
struct CookTimerRing: View {
    let fraction: Double
    let isDone: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(UniColor.timerChip, lineWidth: 6)
            Circle()
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(UniColor.terracotta, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: isDone ? "bell.fill" : "timer")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(UniColor.terracottaInk)
                .symbolEffect(.bounce, options: .repeating, isActive: isDone)
        }
        .accessibilityHidden(true)
    }
}

/// Timers from steps other than the one in focus, so none drops out of
/// sight. Tapping one goes back to its step.
struct CookTimerTray: View {
    let timers: [CookTimer]
    let stepNumber: (UUID) -> Int?
    let open: (CookTimer) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: UniSpace.s2) {
                ForEach(timers) { timer in
                    UniTileButton(action: { open(timer) }) {
                        CookTrayTimer(timer: timer, stepNumber: stepNumber(timer.stepID))
                    }
                }
            }
            .padding(.horizontal, UniSpace.s4)
        }
        .scrollIndicators(.hidden)
    }
}

private struct CookTrayTimer: View {
    let timer: CookTimer
    let stepNumber: Int?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = timer.remaining(at: context.date)
            HStack(spacing: UniSpace.s1) {
                Image(systemName: remaining <= 0 ? "bell.fill" : timer.isPaused ? "pause.fill" : "timer")
                Text(stepNumber.map { "Step \($0)" } ?? "Timer")
                    .foregroundStyle(UniColor.timerChipText.opacity(0.8))
                Text(remaining <= 0 ? "Done" : CookTimerClock.text(remaining))
                    .monospacedDigit()
            }
            .font(UniFont.buttonSmall.font)
            .foregroundStyle(UniColor.timerChipText)
            .padding(.horizontal, UniSpace.s3)
            .frame(height: 32)
            .background(UniColor.timerChip, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(stepNumber.map { "Step \($0)" } ?? "Timer"), \(remaining <= 0 ? "done" : "\(CookTimerClock.spoken(remaining)) left")")
            .accessibilityHint("Goes to its step")
        }
    }
}

nonisolated enum CookTimerClock {
    /// "5:00", or "1:05:00" past an hour, rounded up so a timer reads 0:00
    /// only once it's done.
    static func text(_ remaining: TimeInterval) -> String {
        let total = Int(remaining.rounded(.up))
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    /// "4 minutes 12 seconds", for VoiceOver.
    static func spoken(_ remaining: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        return formatter.string(from: remaining.rounded(.up)) ?? ""
    }
}
