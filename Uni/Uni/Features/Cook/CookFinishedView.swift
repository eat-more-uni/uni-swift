import SwiftUI

/// The moment after the last step: the mascot looks down at the finished dish,
/// then springs up and celebrates in a burst of confetti, while "Completed!"
/// zooms in, then the dish's cover and how the cook went.
struct CookFinishedView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false
    @State private var showsTitle = false
    @State private var showsSummary = false
    @State private var showsContinue = false
    @State private var mascotCue: UniMascotCue?

    let session: CookSession
    let coverRefreshID: UUID
    let done: () -> Void

    var body: some View {
        ZStack {
            UniColor.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: UniSpace.s6)
                mascot
                title
                    .padding(.top, UniSpace.s10)
                summary
                    .padding(.top, UniSpace.s8)
                Spacer(minLength: UniSpace.s6)
                UniWideButton("Continue", tint: UniColor.terracotta, cornerRadius: UniRadius.sm, action: done)
                    .opacity(showsContinue ? 1 : 0)
                    .offset(y: showsContinue || reduceMotion ? 0 : UniSpace.s6)
            }
            .padding(.horizontal, UniSpace.s6)
            .padding(.bottom, UniSpace.s6)
        }
        .sensoryFeedback(.success, trigger: hasArrived)
        .task { await arrive() }
        .task { await celebrate() }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    /// Each part lands a beat after the one above it.
    private func arrive() async {
        let motion: Animation = reduceMotion ? .easeOut(duration: 0.3) : .spring(response: 0.55, dampingFraction: 0.7)
        withAnimation(motion) { hasArrived = true }
        let reveals: [(delay: Int, reveal: () -> Void)] = [
            (120, { showsTitle = true }),
            (260, { showsSummary = true }),
            (260, { showsContinue = true }),
        ]
        for step in reveals {
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(step.delay))
            }
            withAnimation(motion) { step.reveal() }
        }
    }

    /// The mascot's glance down runs 30 frames at 60 fps. Celebrate fires as
    /// it glances back up, so the rig cuts straight into the celebration
    /// rather than ending the glance first, which would drop the trigger.
    private func celebrate() async {
        guard !reduceMotion else { return }
        try? await Task.sleep(for: .milliseconds(180))
        mascotCue = UniMascotCue(.lookDown)
        try? await Task.sleep(for: .milliseconds(380))
        mascotCue = UniMascotCue(.celebrate)
    }

    private var mascot: some View {
        UniMascot(size: 96, cue: mascotCue)
            .scaleEffect(hasArrived || reduceMotion ? 1 : 0.3)
            .opacity(hasArrived ? 1 : 0)
    }

    private var title: some View {
        VStack(spacing: UniSpace.s2) {
            Text("Completed!")
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .foregroundStyle(UniColor.ink1)
            Text(session.recipeTitle)
                .uniText(UniFont.title2)
                .foregroundStyle(UniColor.ink2)
                .multilineTextAlignment(.center)
        }
        .zoomsIn(showsTitle, reduceMotion: reduceMotion)
        .accessibilityElement(children: .combine)
    }

    /// The dish's cover in a rounded square beside its steps and cook time.
    private var summary: some View {
        HStack(spacing: UniSpace.s4) {
            cover
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UniSpace.s1) {
                Text(steps)
                    .uniText(UniFont.title1)
                    .foregroundStyle(UniColor.ink1)
                Text(cookTime)
                    .uniText(UniFont.title2)
                    .foregroundStyle(UniColor.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .zoomsIn(showsSummary, reduceMotion: reduceMotion)
        .accessibilityElement(children: .combine)
    }

    /// The dish's cover, or without one a terracotta wash.
    @ViewBuilder
    private var cover: some View {
        if session.coverPath != nil {
            RecipeCoverImage(path: session.coverPath, refreshID: coverRefreshID)
        } else {
            UniColor.timerChip
        }
    }

    private var steps: String {
        session.steps.count == 1 ? "1 step" : "\(session.steps.count) steps"
    }

    private var cookTime: String {
        let minutes = max(1, Int(Date.now.timeIntervalSince(session.startedAt) / 60))
        return "Cooked in \(DurationText.format(TimerDuration(minimumSeconds: minutes * 60, maximumSeconds: minutes * 60)))"
    }
}

private extension View {
    /// Grows from smaller as it fades in; with Reduce Motion it only fades.
    func zoomsIn(_ isShown: Bool, reduceMotion: Bool) -> some View {
        scaleEffect(isShown || reduceMotion ? 1 : 0.6)
            .opacity(isShown ? 1 : 0)
    }
}
