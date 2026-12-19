import Foundation

nonisolated struct MealRecipePreview: Codable, Equatable, Sendable {
    let title: String
    let ingredients: [String]
    let instructions: [String]
}

nonisolated enum MealRecipeSelection: Equatable, Sendable {
    case kitchen(UUID, MealRecipePreview)
    case shared(UUID, MealRecipePreview)

    var preview: MealRecipePreview {
        switch self {
        case .kitchen(_, let preview), .shared(_, let preview): preview
        }
    }
}

nonisolated struct MealPublishResponse: Decodable {
    let mealID: UUID
    enum CodingKeys: String, CodingKey { case mealID = "meal_id" }
}

nonisolated struct MealSubmission: Encodable, Equatable, Sendable {
    let submissionID: UUID
    let photo: Data
    let recipe: MealRecipeSelection
    let caption: String?

    enum CodingKeys: String, CodingKey {
        case submissionID = "submission_id"
        case kitchenRecipeID = "kitchen_recipe_id"
        case sharedRecipeID = "shared_recipe_id"
        case confirmedRecipe = "confirmed_recipe"
        case photo, caption
    }

    func encode(to encoder: any Encoder) throws {
        var payload = encoder.container(keyedBy: CodingKeys.self)
        try payload.encode(submissionID, forKey: .submissionID)
        try payload.encode(photo, forKey: .photo)
        try payload.encodeIfPresent(caption, forKey: .caption)
        switch recipe {
        case .kitchen(let id, let preview):
            try payload.encode(id, forKey: .kitchenRecipeID)
            try payload.encode(preview, forKey: .confirmedRecipe)
        case .shared(let id, _):
            try payload.encode(id, forKey: .sharedRecipeID)
        }
    }
}

struct MealComposerState {
    private(set) var photo: Data?
    private(set) var photoTicket: UUID?
    private(set) var recipe: MealRecipeSelection?
    private(set) var kitchenID: UUID?
    private(set) var previewTicket: UUID?
    private(set) var submission: MealSubmission?
    private(set) var isSubmitting = false
    private(set) var isBlocked = false
    private(set) var hasUncertainResult = false
    private(set) var posted = false
    var caption = ""

    init(shared: MealRecipeSelection? = nil) { recipe = shared }

    var canEdit: Bool { submission == nil && !isBlocked && !posted }
    var canSubmit: Bool {
        !isSubmitting && !isBlocked && !posted && (submission != nil || (
            photo != nil && recipe != nil && caption.unicodeScalars.count <= 500
        ))
    }

    mutating func beginPhotoLoad() -> UUID? {
        guard canEdit else { return nil }
        let ticket = UUID()
        photo = nil
        photoTicket = ticket
        return ticket
    }

    @discardableResult
    mutating func finishPhotoLoad(_ ticket: UUID, data: Data?) -> Bool {
        guard canEdit, photoTicket == ticket else { return false }
        photoTicket = nil
        photo = data
        return true
    }

    mutating func beginKitchenPreview(_ id: UUID) -> UUID? {
        guard canEdit else { return nil }
        let ticket = UUID()
        recipe = nil
        kitchenID = id
        previewTicket = ticket
        return ticket
    }

    @discardableResult
    mutating func finishKitchenPreview(_ ticket: UUID, fields: MealRecipePreview?) -> Bool {
        guard canEdit, previewTicket == ticket, let kitchenID else { return false }
        previewTicket = nil
        recipe = fields.map { .kitchen(kitchenID, $0) }
        return true
    }

    /// The explicit Post tap freezes what the user saw; an uncertain response
    /// can only retry the same ID and payload. No load triggers a publish.
    mutating func beginSubmission() -> MealSubmission? {
        guard canSubmit else { return nil }
        if submission == nil, let photo, let recipe {
            submission = MealSubmission(submissionID: UUID(), photo: photo, recipe: recipe,
                                        caption: caption.isEmpty ? nil : caption)
        }
        isSubmitting = true
        return submission
    }

    enum Outcome { case posted, uncertain, rejected, recipeChanged, recipeMissing, unavailable }

    mutating func finishSubmission(_ id: UUID, outcome: Outcome) {
        guard isSubmitting, id == submission?.submissionID else { return }
        isSubmitting = false
        switch outcome {
        case .posted:
            hasUncertainResult = false
            posted = true
        case .uncertain:
            hasUncertainResult = true
        case .rejected:
            hasUncertainResult = false
            submission = nil
        case .recipeChanged:
            hasUncertainResult = false
            submission = nil
            recipe = nil
        case .recipeMissing:
            hasUncertainResult = false
            submission = nil
            recipe = nil
            kitchenID = nil
        case .unavailable:
            // A gate failure is terminal for this composer but does not say
            // whether an earlier uncertain attempt committed.
            isBlocked = true
            submission = nil
        }
    }
}
