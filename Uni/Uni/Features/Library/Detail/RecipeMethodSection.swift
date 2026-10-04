import SwiftUI

/// The two pages of a recipe's method.
enum RecipeMethodPage: Int, CaseIterable, Identifiable {
    case ingredients
    case instructions

    var id: Self { self }

    var title: String {
        switch self {
        case .ingredients: "Ingredients"
        case .instructions: "Instructions"
        }
    }

    /// The page a swipe turns to, or nil when the swipe is too short, too
    /// vertical, or runs off the end.
    func turned(by translation: CGSize, threshold: CGFloat = 50) -> RecipeMethodPage? {
        let dx = translation.width
        guard abs(dx) > threshold, abs(dx) > abs(translation.height) * 1.5 else { return nil }
        let target: RecipeMethodPage = dx < 0 ? .instructions : .ingredients
        return target == self ? nil : target
    }
}

/// Ingredients and instructions, a page at a time, straight on the page:
/// each ingredient and step is its own tile. Ingredients come first; the
/// toggle or a sideways swipe turns to the other page.
struct RecipeMethodSection: View {
    let recipe: Recipe
    /// False shows a skeleton of each page until the recipe loads.
    let isLoaded: Bool
    @Binding var page: RecipeMethodPage
    var showDetails: () -> Void = {}
    var titleBottomChanged: (CGFloat) -> Void = { _ in }

    @State private var turnsForward = true
    @State private var pickerProgress: CGFloat?
    @GestureState(resetTransaction: Transaction(animation: UniMotion.glide))
    private var pageDragX: CGFloat = 0
    @State private var pageWidth: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            stickyHeader

            ZStack(alignment: .topLeading) {
                pageContent(for: page)
                    .id(page)
                    .transition(.push(from: turnsForward ? .trailing : .leading))
                    .offset(x: currentPageOffset)

                if let adjacentPage {
                    pageContent(for: adjacentPage)
                        .offset(x: (CGFloat(adjacentPage.rawValue) - pageProgress) * pageStride)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                guard $0.isFinite, $0 > 0, abs(pageWidth - $0) > 0.5 else { return }
                pageWidth = $0
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(swipe)
    }

    private var stickyHeader: some View {
        let pinnedTop = RecipeDetailMetrics.pinnedHeaderTop
        return VStack(alignment: .leading, spacing: UniSpace.s6) {
            titleRow
            pageToggle
        }
        .background(UniColor.canvas)
        .visualEffect { content, geometry in
            let minY = geometry.frame(in: .named(RecipeDetailContent.space)).minY
            return content.offset(y: max(0, pinnedTop - minY))
        }
        .zIndex(1)
    }

    /// The full title and source remain unchanged when the header pins.
    private var titleRow: some View {
        VStack(alignment: .leading, spacing: UniSpace.s1) {
            Text(recipe.displayTitle)
                .uniText(UniFont.section)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: UniSpace.s1) {
                Text(RecipeDetails.sourceLine(for: recipe))
                    .uniText(UniFont.label)
                    .foregroundStyle(UniColor.ink3)
                    .lineLimit(1)
                    .onTapGesture(perform: showDetails)
                    .accessibilityHidden(true)
                UniIconButton(
                    "Recipe details",
                    systemImage: "chevron.down",
                    size: .compact,
                    tint: UniColor.ink3,
                    action: showDetails
                )
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .named(RecipeDetailContent.space)).maxY
        } action: { bottom in
            titleBottomChanged(bottom)
        }
    }

    private var pageToggle: some View {
        UniUnderlinedPicker(
            options: RecipeMethodPage.allCases,
            selection: Binding(get: { page }, set: { turn(to: $0) }),
            title: \.title,
            progress: Binding(
                get: { pickerProgress ?? pageProgress },
                set: { pickerProgress = $0 }
            )
        )
    }

    @ViewBuilder
    private func pageContent(for page: RecipeMethodPage) -> some View {
        switch (page, isLoaded) {
        case (.ingredients, true):
            VStack(alignment: .leading, spacing: UniSpace.s4) {
                RecipeIngredientList(ingredients: recipe.ingredients)
                countFooter(recipe.ingredients.count, singular: "ingredient")
            }
        case (.instructions, true):
            VStack(alignment: .leading, spacing: UniSpace.s4) {
                RecipeStepList(instructions: recipe.instructions, ingredients: recipe.ingredients)
                countFooter(recipe.instructions.count, singular: "instruction")
            }
        case (.ingredients, false):
            ingredientSkeleton
        case (.instructions, false):
            stepSkeleton
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .updating($pageDragX) { value, dragX, _ in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                let atFirstPage = page == .ingredients && value.translation.width > 0
                let atLastPage = page == .instructions && value.translation.width < 0
                dragX = atFirstPage || atLastPage ? 0 : value.translation.width
            }
            .onEnded { value in
                guard let newPage = page.turned(by: value.translation) else { return }
                turn(to: newPage)
            }
    }

    private var pageProgress: CGFloat {
        if let pickerProgress { return pickerProgress }
        guard pageWidth > 0 else { return CGFloat(page.rawValue) }
        return min(1, max(0, CGFloat(page.rawValue) - pageDragX / pageStride))
    }

    private var currentPageOffset: CGFloat {
        (CGFloat(page.rawValue) - pageProgress) * pageStride
    }

    private var pageStride: CGFloat {
        pageWidth + UniSpace.s4
    }

    private var adjacentPage: RecipeMethodPage? {
        let current = CGFloat(page.rawValue)
        guard abs(pageProgress - current) > 0.001 else { return nil }
        return pageProgress > current ? .instructions : .ingredients
    }

    private func turn(to newPage: RecipeMethodPage) {
        guard newPage != page else { return }
        turnsForward = newPage.rawValue > page.rawValue
        withAnimation(UniMotion.glide) { page = newPage }
    }

    private func countFooter(_ count: Int, singular: String) -> some View {
        Text("\(count) \(count == 1 ? singular : singular + "s")")
            .uniText(UniFont.meta)
            .foregroundStyle(UniColor.gray)
    }

    private var ingredientSkeleton: some View {
        VStack(spacing: UniSpace.s2) {
            ForEach(0..<5, id: \.self) { _ in
                SkeletonBar(height: 46)
            }
        }
        .modifier(SkeletonPulse())
    }

    private var stepSkeleton: some View {
        VStack(spacing: UniSpace.s6) {
            ForEach(0..<3, id: \.self) { _ in
                SkeletonBar(height: 88)
            }
        }
        .modifier(SkeletonPulse())
    }
}

/// Every ingredient, its amount in a column of its own.
struct RecipeIngredientList: View {
    let ingredients: [Ingredient]

    var body: some View {
        if ingredients.isEmpty {
            emptyPage("No ingredients yet.")
        } else {
            VStack(spacing: UniSpace.s4) {
                ForEach(ingredients) { ingredient in
                    row(ingredient)
                }
            }
            .padding(.horizontal, UniSpace.s2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ ingredient: Ingredient) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: UniSpace.s3) {
            Text(ingredient.text)
                .uniText(UniFont.body)
                .foregroundStyle(.white)
                .containerRelativeFrame(.horizontal, alignment: .leading) { length, _ in
                    max(0, length * 0.70 - UniSpace.s3)
                }
            Text(ingredient.amountText)
                .font(UniFont.body.font.weight(.semibold))
                .foregroundStyle(UniColor.ink3)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, UniSpace.s1)
        .accessibilityElement(children: .combine)
    }

}

/// Every instruction as a step of its own. Tapping an ingredient chip shows
/// its amount; tapping a timer chip starts it, after choosing a length when
/// it's a range.
struct RecipeStepList: View {
    @Environment(\.timerLauncher) private var timerLauncher
    @State private var popover: ChipPopover?
    @State private var frame: CGRect = .zero

    let instructions: [Instruction]
    var ingredients: [Ingredient] = []

    var body: some View {
        if instructions.isEmpty {
            emptyPage("No instructions yet.")
        } else {
            VStack(spacing: UniSpace.s6) {
                ForEach(Array(instructions.enumerated()), id: \.offset) { index, instruction in
                    RecipeStep(
                        number: index + 1,
                        text: instruction.text,
                        chips: instruction.chipSpans(ingredients: ingredients)
                    ) { chip, chipFrame in
                        tap(chip, at: chipFrame, in: instruction)
                    }
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .uniPopover(item: $popover, anchor: \.anchor) { popover in
                switch popover.content {
                case let .ingredient(card):
                    IngredientCardView(card: card)
                case let .timer(adjustment):
                    TimerAdjuster(adjustment: adjustment) { self.popover = nil }
                }
            }
        }
    }

    private func tap(_ chip: UniChip, at chipFrame: CGRect, in instruction: Instruction) {
        let anchor = chipFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
        switch ChipAction(chipID: chip.id, in: instruction, ingredients: ingredients) {
        case let .showIngredient(card):
            popover = ChipPopover(id: chip.id, anchor: anchor, content: .ingredient(card))
        case let .startTimer(seconds, context):
            popover = nil
            timerLauncher?.launch(seconds: seconds, context: context)
        case let .adjustTimer(adjustment):
            popover = ChipPopover(id: chip.id, anchor: anchor, content: .timer(adjustment))
        case nil:
            popover = nil
        }
    }
}

/// What a tapped chip shows over the step, and where the chip is.
private struct ChipPopover: Identifiable {
    enum Content {
        case ingredient(IngredientCard)
        case timer(TimerAdjustment)
    }

    let id: UUID
    let anchor: CGRect
    let content: Content
}

/// One step: its number over the step text, with annotations drawn as chips.
struct RecipeStep: View {
    let number: Int
    let text: String
    var chips: [UniChipSpan] = []
    var chipTapped: ((UniChip, CGRect) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            Text("Step \(number)")
                .uniText(UniFont.overline)

            Group {
                if chips.isEmpty {
                    Text(text)
                        .uniText(UniFont.body)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    UniChipText(text: text, spans: chips, chipTapped: chipTapped)
                }
            }
        }
        .padding(UniSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
        .accessibilityElement(children: .combine)
    }
}

private func emptyPage(_ message: String) -> some View {
    Text(message)
        .uniText(UniFont.bodySmall)
        .foregroundStyle(UniColor.gray)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, UniSpace.s2)
}

private struct SkeletonBar: View {
    let height: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: UniRadius.md)
            .fill(UniColor.surfaceWarm)
            .frame(maxWidth: .infinity)
            .frame(height: height)
    }
}

/// A slow breathing pulse that marks content as still loading.
private struct SkeletonPulse: ViewModifier {
    func body(content: Content) -> some View {
        content
            .phaseAnimator([1, 0.55]) { content, opacity in
                content.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.9)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Loading recipe")
    }
}
