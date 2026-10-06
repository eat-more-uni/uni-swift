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
    @State private var confirmsEnding = false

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
        .uniConfirm(
            isPresented: $confirmsEnding,
            edge: .top,
            title: "End cooking?",
            message: session.timers.count == 1 ? "Your timer stops." : "Your \(session.timers.count) timers stop.",
            choice: .destructive("End cooking", action: cookMode.end)
        )
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// Ends straight away, unless that would stop running timers.
    private func requestEnd() {
        if session.timers.isEmpty {
            cookMode.end()
        } else {
            confirmsEnding = true
        }
    }

    private var cooking: some View {
        VStack(spacing: 0) {
            CookModeHeader(session: session, close: cookMode.leave, end: requestEnd) { jumpTarget = $0 }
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

/// Close, the recipe's name, and how far through its steps the cook is,
/// with the mascot cheering them along.
private struct CookModeHeader: View {
    let session: CookSession
    let close: () -> Void
    let end: () -> Void
    let scrub: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            HStack(spacing: UniSpace.s3) {
                UniFloatingButton("Leave cook mode", systemImage: "chevron.down", action: close)
                Text(session.recipeTitle)
                    .uniText(UniFont.label)
                    .foregroundStyle(UniColor.ink1)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                UniFloatingButton("End cooking", systemImage: "xmark", action: end)
                    .accessibilityHint("Stops this cook mode and its timers")
            }
            Text("Step \(session.activeIndex + 1) of \(session.steps.count)")
                .uniText(UniFont.meta)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(UniMotion.standard, value: session.activeIndex)
                .padding(.top, UniSpace.s1)
            HStack(spacing: UniSpace.s3) {
                CookMascot(session: session)
                CookProgressBar(activeIndex: session.activeIndex, stepCount: session.steps.count, scrub: scrub)
                    .padding(.vertical, -UniSpace.s3)
            }
        }
        .padding(.horizontal, UniSpace.s4)
        .padding(.top, UniSpace.s2)
        .padding(.bottom, UniSpace.s3)
        .accessibilityElement(children: .contain)
    }
}

/// A thin bar that fills to the step in focus. Dragging along it scrubs
/// through the steps, with a bubble over the finger naming the step.
struct CookProgressBar: View {
    @State private var width: CGFloat = 0
    @State private var scrubX: CGFloat?

    let activeIndex: Int
    let stepCount: Int
    /// Goes to a step as the finger passes over it.
    var scrub: (Int) -> Void = { _ in }

    private var progress: Double {
        stepCount == 0 ? 0 : Double(shownIndex + 1) / Double(stepCount)
    }

    private var shownIndex: Int {
        scrubX.map(step(at:)) ?? activeIndex
    }

    var body: some View {
        Capsule()
            .fill(UniColor.hairline)
            .frame(height: scrubX == nil ? 4 : 6)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(UniColor.terracotta)
                    .frame(width: width * progress)
            }
            .overlay(alignment: .leading) {
                if let scrubX {
                    Text("Step \(shownIndex + 1)")
                        .font(UniFont.buttonSmall.font)
                        .monospacedDigit()
                        .foregroundStyle(UniColor.white)
                        .padding(.horizontal, UniSpace.s3)
                        .frame(height: 28)
                        .background(UniColor.terracotta, in: Capsule())
                        .uniShadow(.floatSmall)
                        .fixedSize()
                        .alignmentGuide(.leading) { size in
                            -min(max(0, scrubX - size.width / 2), max(0, width - size.width))
                        }
                        .offset(y: -30)
                        .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(UniMotion.standard, value: scrubX == nil)
            .animation(UniMotion.glide, value: progress)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // A finger-sized strip around the thin bar.
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(scrubGesture)
            .sensoryFeedback(.selection, trigger: shownIndex)
            .accessibilityElement()
            .accessibilityLabel("Step")
            .accessibilityValue("\(activeIndex + 1) of \(stepCount)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: scrub(min(stepCount - 1, activeIndex + 1))
                case .decrement: scrub(max(0, activeIndex - 1))
                @unknown default: break
                }
            }
    }

    private var scrubGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let before = scrubX.map(step(at:))
                scrubX = min(max(0, value.location.x), width)
                let now = step(at: scrubX ?? 0)
                if now != before { scrub(now) }
            }
            .onEnded { _ in scrubX = nil }
    }

    private func step(at x: CGFloat) -> Int {
        guard stepCount > 0, width > 0 else { return 0 }
        return min(stepCount - 1, max(0, Int(x / width * CGFloat(stepCount))))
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
    /// Each step's bottom in the scroll content, timers included.
    @State private var bottoms: [Int: CGFloat] = [:]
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
                        .onGeometryChange(for: CGRect.self) {
                            $0.frame(in: .named(Self.content))
                        } action: { frame in
                            tops[index] = frame.minY
                            bottoms[index] = frame.maxY
                        }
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
        .scrollTargetBehavior(CookStepStops(ranges: ranges, current: session.activeIndex))
        .scrollIndicators(.hidden)
        // Offsets in content terms, matching the stops and scroll targets.
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            focusNearestStop(to: offset)
        }
        .sensoryFeedback(.selection, trigger: session.activeIndex)
        .onChange(of: session.activeIndex) { chipPopovers.shown = nil }
        // A new timer can land below the screen under a long step; bring it up.
        .onChange(of: session.timers.map(\.id)) { old, new in
            guard let added = new.last(where: { !old.contains($0) }) else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                withAnimation(UniMotion.glide) { position.scrollTo(id: added, anchor: .bottom) }
            }
        }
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
                // A later jump, as while scrubbing, takes over.
                guard jumpingTo == target else { return }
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

    /// The offsets a step keeps focus over: from its stop until its bottom
    /// comes up to the bottom of the carousel. For a step that fits, that's
    /// just its stop.
    private var ranges: [ClosedRange<CGFloat>] {
        session.steps.indices.map { index in
            let stop = stop(for: index)
            let bottom = (bottoms[index] ?? 0) + UniSpace.s4
            return stop...max(stop, bottom - height)
        }
    }

    /// The step whose range holds the scroll, or is nearest it, is the one in
    /// focus. Steps keep their height in and out of focus, so this can't
    /// feed back.
    private func focusNearestStop(to offset: CGFloat) {
        guard hasOpened, jumpingTo == nil,
              let step = CookStepStops(ranges: ranges, current: session.activeIndex).step(at: offset),
              step != session.activeIndex
        else { return }
        session.move(to: step)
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
                .id(timer.id)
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

/// Where scrolling settles in cook mode. Within a step too tall for the
/// screen, scrolling is free; it only snaps when it would cross into another
/// step, landing at that step's stop, or at its bottom when coming up from
/// below. A fling crosses one step at most; a jump can reach any.
struct CookStepStops: ScrollTargetBehavior {
    /// The offsets each step keeps focus over, in step order.
    let ranges: [ClosedRange<CGFloat>]
    let current: Int

    init(ranges: [ClosedRange<CGFloat>], current: Int) {
        self.ranges = ranges
        self.current = current
    }

    /// Steps that all fit on screen, each with a single stop.
    init(stops: [CGFloat], current: Int) {
        self.init(ranges: stops.map { $0...$0 }, current: current)
    }

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard let offset = stop(nearest: target.rect.minY, isFling: context.velocity.dy != 0) else { return }
        target.rect.origin.y = offset
    }

    /// Where a scroll heading for `proposed` settles.
    func stop(nearest proposed: CGFloat, isFling: Bool = true) -> CGFloat? {
        guard !ranges.isEmpty else { return nil }
        if ranges.indices.contains(current), ranges[current].contains(proposed) { return proposed }
        let reachable = isFling
            ? max(0, current - 1)...min(ranges.count - 1, current + 1)
            : 0...(ranges.count - 1)
        guard let nearest = reachable.min(by: { distance(proposed, to: ranges[$0]) < distance(proposed, to: ranges[$1]) })
        else { return nil }
        return min(max(proposed, ranges[nearest].lowerBound), ranges[nearest].upperBound)
    }

    /// The step a scroll at `offset` is on.
    func step(at offset: CGFloat) -> Int? {
        ranges.indices.min { distance(offset, to: ranges[$0]) < distance(offset, to: ranges[$1]) }
    }

    private func distance(_ offset: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
        offset < range.lowerBound ? range.lowerBound - offset : max(0, offset - range.upperBound)
    }
}

