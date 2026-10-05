import SwiftUI

/// The moment after the last step: the dish's cover settles in as the hero,
/// the mascot springs up and celebrates in a burst of confetti, and the cook
/// heads back to their recipes.
struct CookFinishedView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false
    @State private var celebration: UniMascotCue?

    let session: CookSession
    let coverRefreshID: UUID
    let done: () -> Void

    var body: some View {
        ZStack {
            UniColor.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                hero
                message
                Spacer(minLength: UniSpace.s6)
                UniWideButton("Back to recipes", tint: UniColor.terracotta, action: done)
                    .padding(.horizontal, UniSpace.s6)
                    .padding(.bottom, UniSpace.s6)
                    .opacity(hasArrived ? 1 : 0)
                    .offset(y: hasArrived || reduceMotion ? 0 : UniSpace.s6)
            }
        }
        .sensoryFeedback(.success, trigger: hasArrived)
        .task {
            withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .spring(response: 0.7, dampingFraction: 0.62)) {
                hasArrived = true
            }
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(180))
            celebration = UniMascotCue(.celebrate)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    /// The dish's cover, or without one a terracotta wash, since the title
    /// already reads below.
    @ViewBuilder
    private var cover: some View {
        if session.coverPath != nil {
            RecipeCoverImage(path: session.coverPath, refreshID: coverRefreshID)
        } else {
            UniColor.timerChip
        }
    }

    private var hero: some View {
        cover
        .frame(maxWidth: .infinity)
        .frame(height: 300)
        .scaleEffect(hasArrived || reduceMotion ? 1 : 1.18)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: UniRadius.lg, bottomTrailingRadius: UniRadius.lg))
        .overlay(alignment: .bottom) { mascot.offset(y: 44) }
        .ignoresSafeArea(edges: .top)
        .accessibilityHidden(true)
    }

    private var mascot: some View {
        UniMascot(size: 88, cue: celebration)
            .scaleEffect(hasArrived ? 1 : 0.3)
    }

    private var message: some View {
        VStack(spacing: UniSpace.s2) {
            Text("Finished!")
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .foregroundStyle(UniColor.ink1)
            Text(session.recipeTitle)
                .uniText(UniFont.title2)
                .foregroundStyle(UniColor.ink2)
                .multilineTextAlignment(.center)
            Text(summary)
                .uniText(UniFont.meta)
                .padding(.top, UniSpace.s1)
        }
        .padding(.horizontal, UniSpace.s6)
        .padding(.top, UniSpace.s12)
        .opacity(hasArrived ? 1 : 0)
        .offset(y: hasArrived || reduceMotion ? 0 : UniSpace.s4)
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        let steps = session.steps.count == 1 ? "1 step" : "\(session.steps.count) steps"
        let minutes = max(1, Int(Date.now.timeIntervalSince(session.startedAt) / 60))
        return "\(steps) · cooked in \(DurationText.format(TimerDuration(minimumSeconds: minutes * 60, maximumSeconds: minutes * 60)))"
    }
}
