import SwiftUI

/// Whatever starts a countdown. A timer chip hands it a duration and the
/// step the chip is in; how many timers run, and how they alert, is up to
/// the launcher.
@MainActor
protocol TimerLauncher {
    func launch(seconds: Int, context: String)
}

extension EnvironmentValues {
    /// Starts timers from the recipe page. Without one, timer chips do
    /// nothing.
    @Entry var timerLauncher: (any TimerLauncher)? = nil
}

extension Ingredient {
    /// "2 tbsp", or empty when the recipe gives no amount.
    nonisolated var amountText: String {
        [quantity, unit]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

extension Instruction {
    /// Chips for the annotations whose words still match the step, so a
    /// stale one reads as plain text. VoiceOver hears an ingredient's amount
    /// with its chip.
    func chipSpans(ingredients: [Ingredient]) -> [UniChipSpan] {
        annotations
            .filter { $0.fits(text) }
            .map { annotation in
                guard case let .ingredient(link) = annotation,
                      let amount = ingredients.first(where: { $0.id == link.ingredientID })?.amountText,
                      !amount.isEmpty
                else { return annotation.span() }
                return annotation.span(detail: amount)
            }
    }
}

/// What tapping a chip on the recipe page does.
nonisolated enum ChipAction: Equatable {
    case showIngredient(IngredientCard)
    /// A fixed timer starts at once.
    case startTimer(seconds: Int, context: String)
    /// A range lets the cook pick its length first.
    case adjustTimer(TimerAdjustment)

    /// Nil when the chip's annotation, or the ingredient it links, is gone.
    init?(chipID: UUID, in instruction: Instruction, ingredients: [Ingredient]) {
        switch instruction.annotations.first(where: { $0.id == chipID }) {
        case let .ingredient(link):
            guard let ingredient = ingredients.first(where: { $0.id == link.ingredientID }) else { return nil }
            self = .showIngredient(IngredientCard(id: link.id, name: ingredient.text, amount: ingredient.amountText))
        case let .timer(timer) where timer.minimumSeconds == timer.maximumSeconds:
            self = .startTimer(seconds: timer.maximumSeconds, context: instruction.text)
        case let .timer(timer):
            self = .adjustTimer(TimerAdjustment(
                id: timer.id,
                range: timer.minimumSeconds...timer.maximumSeconds,
                context: instruction.text
            ))
        case nil:
            return nil
        }
    }
}

/// An ingredient as its chip's popup shows it.
nonisolated struct IngredientCard: Identifiable, Equatable {
    let id: UUID
    let name: String
    /// Empty when the recipe gives no amount.
    let amount: String
}

/// A timer range the cook is choosing a length within. It starts at the
/// longest, the safer guess for a range like "20 to 25 minutes".
nonisolated struct TimerAdjustment: Identifiable, Equatable {
    let id: UUID
    let range: ClosedRange<Int>
    let context: String
    var seconds: Int

    init(id: UUID, range: ClosedRange<Int>, context: String) {
        self.id = id
        self.range = range
        self.context = context
        seconds = range.upperBound
    }

    /// Whole minutes when both ends are, otherwise seconds.
    var step: Int {
        range.lowerBound % 60 == 0 && range.upperBound % 60 == 0 ? 60 : 1
    }

    @MainActor
    func start(on launcher: (any TimerLauncher)?) {
        launcher?.launch(seconds: min(max(seconds, range.lowerBound), range.upperBound), context: context)
    }
}

/// The ingredient a chip links, with its amount.
struct IngredientCardView: View {
    let card: IngredientCard

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(card.name)
                .uniText(UniFont.label)
                .foregroundStyle(UniColor.ink3)
            Text(card.amount.isEmpty ? "No amount given" : card.amount)
                .uniText(UniFont.bodyLarge)
                .fontWeight(.semibold)
                .foregroundStyle(card.amount.isEmpty ? UniColor.ink3 : UniColor.ink1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Picks a length within a timer range, then starts it.
struct TimerAdjuster: View {
    @Environment(\.timerLauncher) private var launcher
    @State var adjustment: TimerAdjustment
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            HStack(alignment: .firstTextBaseline) {
                Text(label(adjustment.seconds))
                    .uniText(UniFont.bodyLarge)
                    .fontWeight(.semibold)
                    .foregroundStyle(UniColor.timerChipText)
                    .contentTransition(.numericText())
                    .monospacedDigit()
                Spacer(minLength: UniSpace.s3)
                UniTextButton("Start", tint: UniColor.timerChipText) {
                    adjustment.start(on: launcher)
                    dismiss()
                }
                .accessibilityLabel("Start \(label(adjustment.seconds)) timer")
            }

            Slider(
                value: Binding(
                    get: { Double(adjustment.seconds) },
                    set: { adjustment.seconds = Int(($0 / Double(adjustment.step)).rounded()) * adjustment.step }
                ),
                in: Double(adjustment.range.lowerBound)...Double(adjustment.range.upperBound)
            ) {
                Text("Timer length")
            }
            .tint(UniColor.timerChipText)
            .accessibilityValue(label(adjustment.seconds))

            HStack {
                Text(label(adjustment.range.lowerBound))
                Spacer()
                Text(label(adjustment.range.upperBound))
            }
            .uniText(UniFont.meta)
            .accessibilityHidden(true)
        }
    }

    private func label(_ seconds: Int) -> String {
        DurationText.format(TimerDuration(minimumSeconds: seconds, maximumSeconds: seconds))
    }
}
