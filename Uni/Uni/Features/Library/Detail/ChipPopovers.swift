import Observation
import SwiftUI

/// The popover a tapped chip opens over its steps: an ingredient's amount,
/// or the wheels for a timer's length.
@MainActor
@Observable
final class ChipPopovers {
    struct Shown: Identifiable {
        enum Content {
            case ingredient(IngredientCard)
            case timer(TimerChoice)
        }

        let id: UUID
        /// The chip's frame in the host's coordinates.
        let anchor: CGRect
        let content: Content
    }

    var shown: Shown?
    /// The host's frame in global coordinates, so a chip's global frame can
    /// be placed in it at the moment it's tapped.
    @ObservationIgnored var hostFrame: CGRect = .zero

    func show(_ chip: UniChip, at globalFrame: CGRect, in instruction: Instruction, ingredients: [Ingredient]) {
        let anchor = globalFrame.offsetBy(dx: -hostFrame.minX, dy: -hostFrame.minY)
        switch ChipAction(chipID: chip.id, in: instruction, ingredients: ingredients) {
        case let .showIngredient(card):
            shown = Shown(id: chip.id, anchor: anchor, content: .ingredient(card))
        case let .chooseTimer(choice):
            shown = Shown(id: chip.id, anchor: anchor, content: .timer(choice))
        case nil:
            shown = nil
        }
    }
}

extension View {
    /// Hosts the popovers `popovers` shows over this view. `opensCookModeAt`
    /// gives the step number a timer would open cook mode at, or nil inside
    /// cook mode.
    func chipPopovers(
        _ popovers: ChipPopovers,
        opensCookModeAt: @escaping (_ stepID: UUID) -> Int?,
        isAtTimerLimit: @escaping () -> Bool = { false },
        startTimer: @escaping (TimerChoice) -> Void
    ) -> some View {
        @Bindable var popovers = popovers
        return onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { popovers.hostFrame = $0 }
            .uniPopover(item: $popovers.shown, anchor: \.anchor) { shown in
                switch shown.content {
                case let .ingredient(card):
                    IngredientCardView(card: card)
                case let .timer(choice):
                    TimerChoiceView(
                        choice: choice,
                        opensCookModeAt: opensCookModeAt(choice.stepID),
                        isAtLimit: isAtTimerLimit()
                    ) { choice in
                        popovers.shown = nil
                        startTimer(choice)
                    }
                }
            }
    }
}
