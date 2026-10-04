import SwiftUI
import UIKit

/// A recipe's steps one at a time, for cooking from: the step in focus is
/// lit and the rest dim, the bar at the top fills as the cook moves on, and
/// the screen stays awake. Closing it leaves the session and its timers
/// running for when the cook comes back.
struct CookModeView: View {
    @Environment(CookMode.self) private var cookMode
    @State private var jumpTarget: Int?
    @State private var isFinished = false
    @State private var chipPopovers = ChipPopovers()

    let session: CookSession

    var body: some View {
        ZStack {
            cooking
            if isFinished {
                CookFinishedView(session: session, coverRefreshID: session.coverRefreshID, done: cookMode.finish)
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
            }
        }
        .animation(UniMotion.entrance, value: isFinished)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var cooking: some View {
        VStack(spacing: 0) {
            CookModeHeader(session: session, close: cookMode.leave)
            let elsewhere = session.timers(otherThan: session.activeStep?.id)
            if !elsewhere.isEmpty {
                CookTimerTray(timers: elsewhere, stepNumber: session.stepNumber(of:)) { timer in
                    jumpTarget = session.steps.firstIndex { $0.id == timer.stepID }
                }
                .padding(.bottom, UniSpace.s2)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            CookStepCarousel(session: session, chipPopovers: chipPopovers, jumpTarget: $jumpTarget) { isFinished = true }
        }
        .chipPopovers(chipPopovers, opensCookModeAt: { _ in nil }, isAtTimerLimit: { !session.canStartTimer }) { choice in
            Task { await session.startTimer(seconds: choice.seconds, for: choice.stepID) }
        }
        .animation(UniMotion.standard, value: session.timers(otherThan: session.activeStep?.id).map(\.id))
        .background(UniColor.canvas.ignoresSafeArea())
    }
}

/// Close, the recipe's name, and how far through its steps the cook is.
private struct CookModeHeader: View {
    let session: CookSession
    let close: () -> Void

    var body: some View {
        VStack(spacing: UniSpace.s3) {
            HStack(spacing: UniSpace.s3) {
                UniFloatingButton("Leave cook mode", systemImage: "chevron.down", action: close)
                Text(session.recipeTitle)
                    .uniText(UniFont.label)
                    .foregroundStyle(UniColor.ink3)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(session.activeIndex + 1) of \(session.steps.count)")
                    .uniText(UniFont.label)
                    .foregroundStyle(UniColor.ink1)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(UniMotion.standard, value: session.activeIndex)
            }
            CookProgressBar(progress: session.progress)
        }
        .padding(.horizontal, UniSpace.s4)
        .padding(.top, UniSpace.s2)
        .padding(.bottom, UniSpace.s3)
        .accessibilityElement(children: .contain)
    }
}

/// A thin bar that fills to the step in focus.
struct CookProgressBar: View {
    let progress: Double

    var body: some View {
        Capsule()
            .fill(UniColor.hairline)
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(UniColor.terracotta)
                        .frame(width: geometry.size.width * progress)
                }
            }
            .animation(UniMotion.glide, value: progress)
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }
}

/// The steps in a vertical carousel that stops at one step at a time. The
/// first step stops at the top; every later one stops with the bottom of the
/// step before it showing, so a tap goes back. A swipe and a tap land on the
/// same stop. The step in focus is lit and full size; the rest dim and
/// recede, and each change of step ticks.
struct CookStepCarousel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 0
    @State private var position = ScrollPosition()
    /// Each step's top in the scroll content, which doesn't move as it scrolls.
    @State private var tops: [Int: CGFloat] = [:]
    @State private var hasOpened = false
    /// The step a jump is scrolling to. Focus waits for it rather than
    /// lighting each step the scroll passes.
    @State private var jumpingTo: Int?
    let session: CookSession
    /// Hosted above the carousel, so a popover is never clipped by it.
    let chipPopovers: ChipPopovers
    /// A step to scroll to, as when a timer in the tray is tapped.
    @Binding var jumpTarget: Int?
    let finish: () -> Void

    /// How much of the step before the one in focus still shows.
    private let peek: CGFloat = 96
    private static let content = "cookContent"

    var body: some View {
        ScrollView {
            VStack(spacing: UniSpace.s4) {
                ForEach(Array(session.steps.enumerated()), id: \.offset) { index, step in
                    item(index: index, step: step)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.frame(in: .named(Self.content)).minY
                        } action: { tops[index] = $0 }
                }
            }
            .padding(.horizontal, UniSpace.s4)
            .padding(.top, UniSpace.s4)
            // Room under the last step so it can come up into focus too.
            .padding(.bottom, max(0, height - peek))
            .coordinateSpace(.named(Self.content))
        }
        .scrollPosition($position)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .scrollTargetBehavior(CookStepStops(stops: stops, current: session.activeIndex))
        .scrollIndicators(.hidden)
        // Offsets in content terms, matching the stops and scroll targets.
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            focusNearestStop(to: offset)
        }
        .sensoryFeedback(.selection, trigger: session.activeIndex)
        .onChange(of: session.activeIndex) { chipPopovers.shown = nil }
        .onChange(of: tops.count == session.steps.count) { _, isMeasured in
            guard isMeasured, !hasOpened else { return }
            position.scrollTo(y: stop(for: session.activeIndex))
            hasOpened = true
        }
        .onChange(of: jumpTarget) { _, target in
            guard let target else { return }
            jumpTarget = nil
            jumpingTo = target
            withAnimation(UniMotion.glide) {
                position.scrollTo(y: stop(for: target))
            } completion: {
                jumpingTo = nil
                session.move(to: target)
            }
        }
    }

    /// Where the scroll rests with a step in focus: the first at the very
    /// top, every later one with the peek of the step before it above.
    private func stop(for index: Int) -> CGFloat {
        guard index > 0, let top = tops[index] else { return 0 }
        return max(0, top - peek)
    }

    private var stops: [CGFloat] {
        session.steps.indices.map(stop(for:))
    }

    /// The step whose stop is nearest the scroll is the one in focus. Steps
    /// keep their height in and out of focus, so this can't feed back.
    private func focusNearestStop(to offset: CGFloat) {
        guard hasOpened, jumpingTo == nil,
              let nearest = session.steps.indices.min(by: { abs(stop(for: $0) - offset) < abs(stop(for: $1) - offset) }),
              nearest != session.activeIndex
        else { return }
        session.move(to: nearest)
    }

    /// A step with the timers started from it, which stay with it in or out
    /// of focus, so a step's height never changes as focus moves.
    private func item(index: Int, step: Instruction) -> some View {
        let isActive = index == session.activeIndex
        let timers = session.timers(for: step.id)
        return VStack(spacing: UniSpace.s3) {
            CookStepCard(
                number: index + 1,
                step: step,
                chips: step.chipSpans(ingredients: session.ingredients),
                isActive: isActive,
                reduceMotion: reduceMotion
            ) { chip, frame in
                chipPopovers.show(chip, at: frame, in: step, ingredients: session.ingredients)
            }

            ForEach(timers) { timer in
                CookTimerCard(
                    timer: timer,
                    isSilent: session.silentTimerIDs.contains(timer.id),
                    pause: { session.pause(timer.id) },
                    resume: { Task { await session.resume(timer.id) } },
                    stop: { session.cancel(timer.id) }
                )
                .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
            }
            .opacity(isActive ? 1 : 0.38)
            .allowsHitTesting(isActive)

            if index == session.steps.count - 1 {
                UniActionButton(title: "Finish", systemImage: "checkmark", action: finish)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .opacity(isActive ? 1 : 0)
                    .allowsHitTesting(isActive)
                    .accessibilityHidden(!isActive)
                    .accessibilityIdentifier("cook-finish")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isActive else { return }
            jumpTarget = index
        }
        .animation(UniMotion.entrance, value: timers.map(\.id))
    }
}

/// One step in cook mode, in large type, with its chips.
struct CookStepCard: View {
    let number: Int
    let step: Instruction
    let chips: [UniChipSpan]
    let isActive: Bool
    let reduceMotion: Bool
    var chipTapped: ((UniChip, CGRect) -> Void)?

    static let font = UIFont.systemFont(ofSize: 22, weight: .regular)

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            Text("Step \(number)")
                .uniText(UniFont.overline)
                .foregroundStyle(isActive ? UniColor.terracottaInk : UniColor.gray)

            if chips.isEmpty {
                Text(step.text)
                    .font(Font(Self.font))
                    .foregroundStyle(UniColor.ink1)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                UniChipText(text: step.text, spans: chips, font: Self.font, color: UniColor.ink1, chipTapped: chipTapped)
                    .allowsHitTesting(isActive)
            }
        }
        .padding(UniSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.lg))
        .uniShadow(isActive ? .pop : .none)
        .opacity(isActive ? 1 : 0.38)
        .scaleEffect(isActive || reduceMotion ? 1 : 0.95)
        .animation(UniMotion.glide, value: isActive)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Settles every scroll on a step's stop. A fling goes one step either way
/// at most, whichever stop is nearest where it would have come to rest. A
/// scroll with no fling behind it, like a jump to a step, goes to whichever
/// stop is nearest its target.
struct CookStepStops: ScrollTargetBehavior {
    let stops: [CGFloat]
    let current: Int

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard let stop = stop(nearest: target.rect.minY, isFling: context.velocity.dy != 0) else { return }
        target.rect.origin.y = stop
    }

    /// The stop a scroll heading for `proposed` settles on: for a fling, one
    /// step either way at most, however hard.
    func stop(nearest proposed: CGFloat, isFling: Bool = true) -> CGFloat? {
        guard !stops.isEmpty else { return nil }
        let reachable = isFling
            ? max(0, current - 1)...min(stops.count - 1, current + 1)
            : 0...(stops.count - 1)
        return reachable
            .min { abs(stops[$0] - proposed) < abs(stops[$1] - proposed) }
            .map { stops[$0] }
    }
}

