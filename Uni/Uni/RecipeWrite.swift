import Foundation

nonisolated struct RecipeWrite: Encodable {
    let title: String
    let sourceURL: String?
    let sourceName: String?
    let notes: String?
    let status: RecipeStatus
    let origin: RecipeOrigin?
    let copiedFromRecipeID: UUID?
    let socialAudience: RecipeSocialAudience?
    let tags: [String]
    let ingredients: [IngredientWrite]
    let instructions: [InstructionWrite]

    init(
        title: String,
        sourceURL: String?,
        sourceName: String?,
        notes: String?,
        status: RecipeStatus,
        origin: RecipeOrigin? = nil,
        copiedFromRecipeID: UUID? = nil,
        socialAudience: RecipeSocialAudience? = nil,
        tags: [String] = [],
        ingredients: [IngredientWrite],
        instructions: [InstructionWrite]
    ) {
        self.title = title
        self.sourceURL = sourceURL
        self.sourceName = sourceName
        self.notes = notes
        self.status = status
        self.origin = origin
        self.copiedFromRecipeID = copiedFromRecipeID
        self.socialAudience = socialAudience
        self.tags = tags
        self.ingredients = ingredients
        self.instructions = instructions
    }

    init(recipe: Recipe) {
        title = recipe.title
        sourceURL = recipe.sourceURL
        sourceName = recipe.sourceName
        notes = recipe.notes
        status = recipe.status
        origin = nil
        copiedFromRecipeID = nil
        socialAudience = nil
        tags = recipe.tags
        ingredients = recipe.ingredients.map(IngredientWrite.init)
        instructions = recipe.instructions.map(InstructionWrite.init)
    }
}

nonisolated enum RecipeOrigin: String, Codable, Sendable {
    case original
    case imported = "import"
    case copy
}

nonisolated enum RecipeSocialAudience: String, Codable, Sendable {
    case `private`
    case `public`
}

nonisolated struct IngredientWrite: Encodable {
    /// The ingredient's lasting ID: the stored one, or one the app made when
    /// the cook added it. Annotations link to it.
    let id: UUID
    let text: String
    let quantity: String?
    let unit: String?

    init(id: UUID, text: String, quantity: String?, unit: String?) {
        self.id = id
        self.text = text
        self.quantity = quantity
        self.unit = unit
    }

    init(_ ingredient: Ingredient) {
        id = ingredient.id
        text = ingredient.text
        quantity = ingredient.quantity
        unit = ingredient.unit
    }
}

nonisolated struct InstructionWrite: Encodable {
    /// The instruction's lasting ID, kept the way an ingredient's is.
    let id: UUID
    let text: String
    let annotations: [InstructionAnnotation]

    init(id: UUID, text: String, annotations: [InstructionAnnotation] = []) {
        self.id = id
        self.text = text
        self.annotations = annotations
    }

    init(_ instruction: Instruction) {
        id = instruction.id
        text = instruction.text
        annotations = instruction.annotations
    }
}
