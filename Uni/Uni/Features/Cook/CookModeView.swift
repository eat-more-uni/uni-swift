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
        .chipPopovers(chipPopovers, opensCookModeAt: { _ in nil }) { choice in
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

/// The steps in a vertical carousel that snaps one step at a time. The step
/// it snaps to is lit and full size, with the bottom of the step before it
/// still showing so a tap goes back; the rest dim and recede. Each change of
/// step ticks.
///
/// Focus follows the step the scroll view snaps to, never the layout, so a
/// step growing as it lights can't move focus on its own.
struct CookStepCarousel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 0
    @State private var scrolledStep: Int?
    let session: CookSession
    /// Hosted above the carousel, so a popover is never clipped by it.
    let chipPopovers: ChipPopovers
    /// A step to scroll to, as when a timer in the tray is tapped.
    @Binding var jumpTarget: Int?
    let finish: () -> Void

    /// Room above the step in focus, where the one before it peeks in.
    private let peek: CGFloat = 96

    init(session: CookSession, chipPopovers: ChipPopovers, jumpTarget: Binding<Int?>, finish: @escaping () -> Void) {
        self.session = session
        self.chipPopovers = chipPopovers
        _jumpTarget = jumpTarget
        self.finish = finish
        _scrolledStep = State(initialValue: session.activeIndex)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: UniSpace.s4) {
                // Identified by index, which the scroll position binds to.
                ForEach(Array(session.steps.enumerated()), id: \.offset) { index, step in
                    item(index: index, step: step)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, UniSpace.s4)
        }
        .scrollPosition(id: $scrolledStep, anchor: .top)
        .contentMargins(.top, peek, for: .scrollContent)
        // Room under the last step so it can come up into focus too.
        .contentMargins(.bottom, max(0, height - peek - UniSpace.s12), for: .scrollContent)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .snapsOneStepAtATime()
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: session.activeIndex)
        .onChange(of: scrolledStep) { _, step in
            guard let step else { return }
            session.move(to: step)
        }
        .onChange(of: session.activeIndex) { _, index in
            chipPopovers.shown = nil
            // A timer started from the recipe page can move the session.
            if scrolledStep != index {
                withAnimation(UniMotion.glide) { scrolledStep = index }
            }
        }
        .onChange(of: jumpTarget) { _, target in
            guard let target else { return }
            withAnimation(UniMotion.glide) { scrolledStep = target }
            jumpTarget = nil
        }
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

private extension View {
    /// Snaps to each step, and from iOS 18 moves one step per swipe however
    /// hard it is.
    @ViewBuilder
    func snapsOneStepAtATime() -> some View {
        if #available(iOS 18.0, *) {
            scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        } else {
            scrollTargetBehavior(.viewAligned)
        }
    }
}
