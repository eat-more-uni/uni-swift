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

    /// Which way the page just turned, so the new one slides in from there.
    @State private var turnsForward = true

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            pageToggle

            ZStack(alignment: .top) {
                pageContent
                    .id(page)
                    .transition(.push(from: turnsForward ? .trailing : .leading))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .contentShape(Rectangle())
        .simultaneousGesture(swipe)
    }

    private var pageToggle: some View {
        UniSegmentedPicker(
            options: RecipeMethodPage.allCases,
            selection: Binding(get: { page }, set: { turn(to: $0) }),
            title: \.title,
            count: { isLoaded ? count(of: $0) : nil }
        )
    }

    @ViewBuilder
    private var pageContent: some View {
        switch (page, isLoaded) {
        case (.ingredients, true):
            RecipeIngredientList(ingredients: recipe.ingredients)
        case (.instructions, true):
            RecipeStepList(instructions: recipe.instructions)
        case (.ingredients, false):
            ingredientSkeleton
        case (.instructions, false):
            stepSkeleton
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard let newPage = page.turned(by: value.translation) else { return }
                turn(to: newPage)
            }
    }

    private func turn(to newPage: RecipeMethodPage) {
        guard newPage != page else { return }
        turnsForward = newPage.rawValue > page.rawValue
        withAnimation(.smooth(duration: 0.3)) { page = newPage }
    }

    private func count(of option: RecipeMethodPage) -> Int {
        switch option {
        case .ingredients: recipe.ingredients.count
        case .instructions: recipe.instructions.count
        }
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
        VStack(spacing: UniSpace.s3) {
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
            VStack(spacing: UniSpace.s2) {
                ForEach(Array(ingredients.enumerated()), id: \.offset) { _, ingredient in
                    row(ingredient)
                }
            }
        }
    }

    private func row(_ ingredient: Ingredient) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: UniSpace.s3) {
            Text(amount(of: ingredient))
                .uniText(UniFont.label)
                .foregroundStyle(UniColor.ink1)
                .frame(width: 76, alignment: .leading)
            Text(ingredient.text)
                .uniText(UniFont.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, UniSpace.s4)
        .padding(.vertical, UniSpace.s3)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
        .accessibilityElement(children: .combine)
    }

    private func amount(of ingredient: Ingredient) -> String {
        [ingredient.quantity, ingredient.unit]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Every instruction as a step of its own.
struct RecipeStepList: View {
    let instructions: [Instruction]

    var body: some View {
        if instructions.isEmpty {
            emptyPage("No instructions yet.")
        } else {
            VStack(spacing: UniSpace.s3) {
                ForEach(Array(instructions.enumerated()), id: \.offset) { index, instruction in
                    RecipeStep(
                        number: index + 1,
                        total: instructions.count,
                        text: instruction.text,
                        chips: instruction.annotations.map(\.chip)
                    )
                }
            }
        }
    }
}

/// One step: a numbered badge over the step's text, its annotations drawn
/// as chips.
struct RecipeStep: View {
    let number: Int
    let total: Int
    let text: String
    var chips: [UniChip] = []

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            HStack(spacing: UniSpace.s2) {
                Text("\(number)")
                    .uniText(UniFont.badge)
                    .foregroundStyle(UniColor.ink1)
                    .frame(width: 28, height: 28)
                    .background(UniColor.surfaceWarm2, in: Circle())
                Text("Step \(number) of \(total)")
                    .uniText(UniFont.overline)
            }

            if chips.isEmpty {
                Text(text)
                    .uniText(UniFont.body)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                UniChipText(text: text, chips: chips)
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
