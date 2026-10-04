import SwiftUI

/// The timers counting down, oldest first, floating at the bottom of the
/// recipe page. A finished timer rings until it's dismissed.
struct RunningTimerStack: View {
    @Environment(RecipeTimers.self) private var timers: RecipeTimers?

    var body: some View {
        if let timers, !timers.running.isEmpty {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing: UniSpace.s2) {
                    ForEach(timers.running) { timer in
                        RunningTimerRow(timer: timer, remaining: timers.remaining(for: timer.id) ?? 0) {
                            withAnimation(UniMotion.standard) { timers.cancel(id: timer.id) }
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .animation(UniMotion.entrance, value: timers.running.map(\.id))
        }
    }
}

private struct RunningTimerRow: View {
    let timer: RecipeTimers.Running
    let remaining: Int
    let cancel: () -> Void

    private var isDone: Bool { remaining == 0 }

    var body: some View {
        HStack(spacing: UniSpace.s2) {
            Image(systemName: isDone ? "bell.fill" : "timer")
                .symbolEffect(.bounce, options: .repeating, isActive: isDone)
            Text(isDone ? "Done" : RecipeTimers.clock(remaining))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
            UniIconButton(
                isDone ? "Dismiss timer" : "Cancel timer",
                systemImage: "xmark",
                size: .compact,
                tint: UniColor.white,
                action: cancel
            )
        }
        .font(UniFont.buttonSmall.font)
        .foregroundStyle(UniColor.white)
        .padding(.leading, UniSpace.s3)
        .padding(.trailing, UniSpace.s1)
        .frame(height: 36)
        .background(UniColor.terracotta, in: Capsule())
        .uniShadow(.floatSmall)
        .sensoryFeedback(.success, trigger: isDone)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isDone ? "\(timer.label) timer done" : "\(timer.label) timer, \(RecipeTimers.clock(remaining)) left")
    }
}
