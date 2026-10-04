import SwiftUI
import UIKit

/// Which step cook mode opens on.
struct CookStart: Identifiable {
    let id = UUID()
    let stepIndex: Int
    /// A timer to start at that step as cook mode opens.
    var timerSeconds: Int?
}

/// A recipe's steps one at a time, for cooking from: the step in focus is
/// lit and the rest dim, the bar at the top fills as the cook moves on, and
/// the screen stays awake.
struct CookModeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: CookSession
    @State private var jumpTarget: Int?
    @State private var confirmsLeaving = false

    let ingredients: [Ingredient]
    let start: CookStart

    init(recipe: Recipe, start: CookStart, alerts: (any TimerAlerts)? = nil) {
        _session = State(initialValue: CookSession(
            recipeTitle: recipe.displayTitle,
            steps: recipe.instructions,
            startingAt: start.stepIndex,
            alerts: alerts
        ))
        ingredients = recipe.ingredients
        self.start = start
    }

    var body: some View {
        VStack(spacing: 0) {
            CookModeHeader(session: session, close: requestClose)
            let elsewhere = session.timers(otherThan: session.activeStep?.id)
            if !elsewhere.isEmpty {
                CookTimerTray(timers: elsewhere, stepNumber: session.stepNumber(of:)) { timer in
                    jumpTarget = session.steps.firstIndex { $0.id == timer.stepID }
                }
                .padding(.bottom, UniSpace.s2)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            CookStepCarousel(session: session, ingredients: ingredients, jumpTarget: $jumpTarget)
        }
        .animation(UniMotion.standard, value: session.timers.map(\.id))
        .background(UniColor.canvas.ignoresSafeArea())
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .task {
            guard let seconds = start.timerSeconds, let step = session.activeStep else { return }
            await session.startTimer(seconds: seconds, for: step.id)
        }
        .uniConfirm(
            isPresented: $confirmsLeaving,
            edge: .top,
            title: session.timers.count == 1 ? "Stop your timer?" : "Stop your \(session.timers.count) timers?",
            message: "Leaving cook mode stops its timers.",
            choice: .destructive("Stop and leave", action: close)
        )
    }

    private func requestClose() {
        if session.timers.isEmpty {
            close()
        } else {
            confirmsLeaving = true
        }
    }

    private func close() {
        session.end()
        dismiss()
    }
}

/// Close, the recipe's name, and how far through its steps the cook is.
private struct CookModeHeader: View {
    let session: CookSession
    let close: () -> Void

    var body: some View {
        VStack(spacing: UniSpace.s3) {
            HStack(spacing: UniSpace.s3) {
                UniFloatingButton("Close cook mode", systemImage: "xmark", action: close)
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
/// at the focus line is lit and full size; the rest dim and recede. Each
/// change of step ticks.
struct CookStepCarousel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 0
    @State private var chipPopovers = ChipPopovers()
    @State private var scrolledStep: Int?
    /// Where each laid-out step's top sits in the carousel.
    @State private var tops: [Int: CGFloat] = [:]
    /// False until the carousel has scrolled to the step cook mode opened
    /// at, so the first layout can't move focus back to step 1.
    @State private var hasSettled = false
    let session: CookSession
    let ingredients: [Ingredient]
    /// A step to scroll to, as when a timer in the tray is tapped.
    @Binding var jumpTarget: Int?

    /// How far below the top of the carousel the step in focus sits.
    private let focusInset: CGFloat = UniSpace.s6
    private static let space = "cookCarousel"

    var body: some View {
        ScrollView {
            LazyVStack(spacing: UniSpace.s4) {
                // Identified by index, which the scroll position binds to.
                ForEach(Array(session.steps.enumerated()), id: \.offset) { index, step in
                    item(index: index, step: step)
                        .onGeometryChange(for: CGFloat.self) { geometry in
                            geometry.frame(in: .named(Self.space)).minY
                        } action: { top in
                            tops[index] = top
                            focusNearestStep()
                        }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, UniSpace.s4)
        }
        .scrollPosition(id: $scrolledStep, anchor: .top)
        .contentMargins(.top, focusInset, for: .scrollContent)
        // Room under the last step so it can come up to the focus line.
        .contentMargins(.bottom, max(0, height * 0.7), for: .scrollContent)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .snapsOneStepAtATime()
        .scrollIndicators(.hidden)
        .coordinateSpace(.named(Self.space))
        .sensoryFeedback(.selection, trigger: session.activeIndex)
        .chipPopovers(chipPopovers, opensCookModeAt: { _ in nil }) { choice in
            Task { await session.startTimer(seconds: choice.seconds, for: choice.stepID) }
        }
        .onChange(of: session.activeIndex) { chipPopovers.shown = nil }
        .onChange(of: jumpTarget) { _, target in
            guard let target else { return }
            withAnimation(UniMotion.glide) { scrolledStep = target }
            jumpTarget = nil
        }
        .onChange(of: height > 0) { _, isMeasured in
            guard isMeasured, !hasSettled else { return }
            openAtStartingStep()
        }
    }

    /// Scrolls to the step cook mode opened at once there's room under the
    /// last step to bring it up, then lets scrolling move the focus.
    private func openAtStartingStep() {
        let start = session.activeIndex
        Task {
            await Task.yield()
            scrolledStep = start
            try? await Task.sleep(for: .milliseconds(350))
            hasSettled = true
            focusNearestStep()
        }
    }

    /// The step whose top is nearest the focus line is the one in focus.
    private func focusNearestStep() {
        guard hasSettled, let nearest = tops.min(by: { abs($0.value - focusInset) < abs($1.value - focusInset) })?.key,
              nearest != session.activeIndex
        else { return }
        session.move(to: nearest)
    }

    /// A step, and under it while it's in focus, the timers started from it.
    private func item(index: Int, step: Instruction) -> some View {
        let isActive = index == session.activeIndex
        return VStack(spacing: UniSpace.s3) {
            CookStepCard(
                number: index + 1,
                step: step,
                chips: step.chipSpans(ingredients: ingredients),
                isActive: isActive,
                reduceMotion: reduceMotion
            ) { chip, frame in
                chipPopovers.show(chip, at: frame, in: step, ingredients: ingredients)
            }
            .onTapGesture {
                guard !isActive else { return }
                jumpTarget = index
            }

            if isActive {
                ForEach(session.timers(for: step.id)) { timer in
                    CookTimerCard(
                        timer: timer,
                        isSilent: session.silentTimerIDs.contains(timer.id),
                        pause: { session.pause(timer.id) },
                        resume: { Task { await session.resume(timer.id) } },
                        stop: { session.cancel(timer.id) }
                    )
                    .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
                }
            }
        }
        .animation(UniMotion.entrance, value: session.timers(for: step.id).map(\.id))
        .animation(UniMotion.glide, value: isActive)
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
