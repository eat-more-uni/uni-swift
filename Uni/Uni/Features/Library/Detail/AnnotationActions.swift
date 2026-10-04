import SwiftUI

extension EnvironmentValues {
    /// Opens cook mode from the recipe page, at a step and optionally with a
    /// timer already running.
    @Entry var startCooking: ((CookStart) -> Void)? = nil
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

/// What tapping a chip does.
nonisolated enum ChipAction: Equatable {
    case showIngredient(IngredientCard)
    /// A timer opens the duration wheels at its length, or a range's longest.
    case chooseTimer(TimerChoice)

    /// Nil when the chip's annotation, or the ingredient it links, is gone.
    init?(chipID: UUID, in instruction: Instruction, ingredients: [Ingredient]) {
        switch instruction.annotations.first(where: { $0.id == chipID }) {
        case let .ingredient(link):
            guard let ingredient = ingredients.first(where: { $0.id == link.ingredientID }) else { return nil }
            self = .showIngredient(IngredientCard(id: link.id, name: ingredient.text, amount: ingredient.amountText))
        case let .timer(timer):
            self = .chooseTimer(TimerChoice(id: timer.id, stepID: instruction.id, seconds: timer.maximumSeconds))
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

/// A timer the cook is about to start from a step. It opens at the
/// annotation's length, or the longest of a range like "20 to 25 minutes",
/// the safer guess.
nonisolated struct TimerChoice: Identifiable, Equatable {
    let id: UUID
    let stepID: UUID
    var seconds: Int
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

/// The duration wheels and Start. Outside cook mode, starting also opens
/// cook mode at the timer's step, which the line under Start says.
struct TimerChoiceView: View {
    @State var choice: TimerChoice
    /// The step cook mode will open at, or nil inside cook mode.
    var opensCookModeAt: Int?
    /// True once cook mode has as many timers as it runs at once.
    var isAtLimit = false
    let start: (TimerChoice) -> Void

    var body: some View {
        if isAtLimit {
            Text("Woah, multitasking too much? Too many timers open.")
                .uniText(UniFont.bodyLarge)
                .foregroundStyle(UniColor.ink1)
                .multilineTextAlignment(.center)
                .frame(width: 248)
                .padding(.vertical, UniSpace.s2)
        } else {
            VStack(alignment: .leading, spacing: UniSpace.s3) {
                UniDurationWheels(seconds: $choice.seconds)
                    .frame(width: 248)

                UniWideButton("Start timer", tint: UniColor.terracotta) {
                    start(choice)
                }
                .disabled(choice.seconds <= 0)
                .accessibilityHint(opensCookModeAt.map { "Opens cook mode at step \($0)" } ?? "")

                if let opensCookModeAt {
                    Text("Opens cook mode at step \(opensCookModeAt)")
                        .uniText(UniFont.meta)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}
