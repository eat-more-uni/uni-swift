import SwiftUI
import UIKit

/// Which step cook mode opens on.
struct CookStart: Identifiable {
    let stepIndex: Int
    var id: Int { stepIndex }
}

/// A recipe's steps one at a time, for cooking from: the step in focus is
/// lit and the rest dim, the bar at the top fills as the cook moves on, and
/// the screen stays awake.
struct CookModeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: CookSession

    let ingredients: [Ingredient]

    init(recipe: Recipe, start: CookStart) {
        _session = State(initialValue: CookSession(
            recipeTitle: recipe.displayTitle,
            steps: recipe.instructions,
            startingAt: start.stepIndex
        ))
        ingredients = recipe.ingredients
    }

    var body: some View {
        VStack(spacing: 0) {
            CookModeHeader(session: session, close: close)
            CookStepCarousel(session: session, ingredients: ingredients)
        }
        .background(UniColor.canvas.ignoresSafeArea())
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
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
    let session: CookSession
    let ingredients: [Ingredient]

    /// How far below the top of the carousel the step in focus sits.
    private let focusInset: CGFloat = UniSpace.s6
    private static let space = "cookCarousel"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: UniSpace.s4) {
                    ForEach(Array(session.steps.enumerated()), id: \.element.id) { index, step in
                        CookStepCard(
                            number: index + 1,
                            step: step,
                            chips: step.chipSpans(ingredients: ingredients),
                            isActive: index == session.activeIndex,
                            reduceMotion: reduceMotion
                        )
                        .id(index)
                        .onGeometryChange(for: Bool.self) { geometry in
                            let frame = geometry.frame(in: .named(Self.space))
                            return frame.minY <= focusInset + 1 && frame.maxY > focusInset + 1
                        } action: { isAtFocus in
                            if isAtFocus { session.move(to: index) }
                        }
                        .onTapGesture {
                            withAnimation(UniMotion.glide) { proxy.scrollTo(index, anchor: .top) }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, UniSpace.s4)
            }
            .contentMargins(.top, focusInset, for: .scrollContent)
            // Room under the last step so it can come up to the focus line.
            .contentMargins(.bottom, max(0, height * 0.7), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .snapsOneStepAtATime()
            .scrollIndicators(.hidden)
            .coordinateSpace(.named(Self.space))
            .sensoryFeedback(.selection, trigger: session.activeIndex)
            .onAppear { proxy.scrollTo(session.activeIndex, anchor: .top) }
        }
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
