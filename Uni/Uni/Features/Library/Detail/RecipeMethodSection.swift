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
            if !recipe.tags.isEmpty {
                TagFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                    ForEach(recipe.tags, id: \.self) { tag in
                        Label(tag, systemImage: "tag")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(UniColor.ink2)
                            .padding(.horizontal, UniSpace.s2)
                            .frame(height: 26)
                            .background(
                                UniColor.surfaceWarm,
                                in: RoundedRectangle(cornerRadius: UniRadius.xs)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: UniRadius.xs)
                                    .stroke(UniColor.hairlineStrong, lineWidth: 1)
                            }
                    }
                }
                .padding(.top, UniSpace.s1)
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
/// its amount; tapping a timer chip picks its length, then starts it in cook
/// mode at that step.
struct RecipeStepList: View {
    @Environment(\.startCooking) private var startCooking
    /// The page's popovers, hosted above its scroll view so none is clipped.
    @Environment(ChipPopovers.self) private var hostedPopovers: ChipPopovers?
    @State private var ownPopovers = ChipPopovers()

    let instructions: [Instruction]
    var ingredients: [Ingredient] = []

    private var popovers: ChipPopovers { hostedPopovers ?? ownPopovers }

    var body: some View {
        if instructions.isEmpty {
            emptyPage("No instructions yet.")
        } else {
            let steps = VStack(spacing: UniSpace.s6) {
                ForEach(Array(instructions.enumerated()), id: \.offset) { index, instruction in
                    RecipeStep(
                        number: index + 1,
                        text: instruction.text,
                        chips: instruction.chipSpans(ingredients: ingredients)
                    ) { chip, chipFrame in
                        popovers.show(chip, at: chipFrame, in: instruction, ingredients: ingredients)
                    }
                }
            }
            // A hosted popover stays put while the page scrolls, so it closes.
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { _ in
                if hostedPopovers?.shown != nil { hostedPopovers?.shown = nil }
            }

            if hostedPopovers == nil {
                steps.chipPopovers(ownPopovers, opensCookModeAt: stepNumber) { choice in
                    startTimer(choice)
                }
            } else {
                steps
            }
        }
    }

    private func stepNumber(of stepID: UUID) -> Int? {
        instructions.firstIndex { $0.id == stepID }.map { $0 + 1 }
    }

    private func startTimer(_ choice: TimerChoice) {
        guard let index = instructions.firstIndex(where: { $0.id == choice.stepID }) else { return }
        startCooking?(CookStart(stepIndex: index, timerSeconds: choice.seconds))
    }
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
