import SwiftUI

/// The moment after the last step: the dish's cover settles in as the hero,
/// a seal springs up in a burst of confetti, and the cook heads back to
/// their recipes.
struct CookFinishedView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false
    @State private var burstStart: Date?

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

            if let burstStart, !reduceMotion {
                ConfettiBurst(start: burstStart)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
            }
        }
        .sensoryFeedback(.success, trigger: hasArrived)
        .task {
            withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .spring(response: 0.7, dampingFraction: 0.62)) {
                hasArrived = true
            }
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(180))
            burstStart = .now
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
        .overlay(alignment: .bottom) { seal.offset(y: 44) }
        .ignoresSafeArea(edges: .top)
        .accessibilityHidden(true)
    }

    private var seal: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 38, weight: .bold))
            .foregroundStyle(UniColor.white)
            .frame(width: 88, height: 88)
            .background(UniGradient.cta, in: Circle())
            .overlay(Circle().strokeBorder(UniColor.canvas, lineWidth: 5))
            .uniShadow(.floatMedium)
            .scaleEffect(hasArrived ? 1 : 0.3)
            .rotationEffect(.degrees(hasArrived || reduceMotion ? 0 : -30))
            .symbolEffect(.bounce, value: hasArrived)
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

/// Paper confetti thrown up from the seal, falling and spinning away over
/// about two seconds.
private struct ConfettiBurst: View {
    let start: Date

    private static let pieces: [Piece] = (0..<70).map { Piece(seed: $0) }
    private static let colors: [Color] = [
        UniColor.terracotta, UniColor.terracottaLight, UniColor.terracottaBright, UniColor.surfaceWarm2, UniColor.ink1,
    ]
    private static let lifetime: TimeInterval = 2.2
    /// Where the seal sits: the bottom of the hero, in screen points.
    private static let sealCenter: CGFloat = 300

    var body: some View {
        TimelineView(.animation) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                guard elapsed < Self.lifetime else { return }
                let origin = CGPoint(x: size.width / 2, y: Self.sealCenter)
                for piece in Self.pieces {
                    let t = elapsed
                    let x = origin.x + piece.velocity.dx * t
                    let y = origin.y + piece.velocity.dy * t + 0.5 * 900 * t * t
                    let fade = max(0, 1 - t / Self.lifetime)
                    var pieceContext = context
                    pieceContext.opacity = fade
                    pieceContext.translateBy(x: x, y: y)
                    pieceContext.rotate(by: .degrees(piece.spin * t * 360))
                    let rect = CGRect(x: -piece.size.width / 2, y: -piece.size.height / 2, width: piece.size.width, height: piece.size.height)
                    pieceContext.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(Self.colors[piece.color]))
                }
            }
        }
    }

    private struct Piece {
        let velocity: CGVector
        let spin: Double
        let size: CGSize
        let color: Int

        init(seed: Int) {
            var generator = SeededGenerator(seed: UInt64(seed) &* 2_654_435_761 &+ 1)
            let angle = Double.random(in: (-.pi * 0.95)...(-.pi * 0.05), using: &generator)
            let speed = Double.random(in: 380...820, using: &generator)
            velocity = CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed)
            spin = Double.random(in: -2.5...2.5, using: &generator)
            size = CGSize(width: Double.random(in: 6...11, using: &generator), height: Double.random(in: 9...16, using: &generator))
            color = Int.random(in: 0..<5, using: &generator)
        }
    }
}

/// The same confetti every time, so the burst is designed, not dice.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
