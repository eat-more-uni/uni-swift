import Foundation

@main struct MealComposerHarness {
    @MainActor static func main() throws {
        let a = UUID()
        let b = UUID()
        let first = MealRecipePreview(title: "Toast", ingredients: ["Bread"], instructions: ["Toast."])
        let changed = MealRecipePreview(title: "Toast", ingredients: ["Bread", "Oil"], instructions: ["Toast."])
        let photo = Data([1, 2, 3])
        var model = MealComposerState()

        precondition(model.beginSubmission() == nil, "empty composer must not post")
        let cancelledPhoto = model.beginPhotoLoad()!
        model.finishPhotoLoad(cancelledPhoto, data: nil)
        precondition(model.photo == nil && model.beginSubmission() == nil, "cancelled picker cannot post")
        let livePhoto = model.beginPhotoLoad()!
        precondition(!model.finishPhotoLoad(cancelledPhoto, data: Data([0])), "ignore cancelled load completion")
        model.finishPhotoLoad(livePhoto, data: photo)
        precondition(model.beginSubmission() == nil, "photo alone cannot post")

        let staleRecipe = model.beginKitchenPreview(a)!
        let currentRecipe = model.beginKitchenPreview(b)!
        precondition(!model.finishKitchenPreview(staleRecipe, fields: first), "ignore cancelled recipe response")
        precondition(model.beginSubmission() == nil, "loading preview is not confirmation")
        model.finishKitchenPreview(currentRecipe, fields: first)
        precondition(model.submission == nil, "choosing a recipe must not submit automatically")

        model.caption = String(repeating: "é", count: 501)
        precondition(model.beginSubmission() == nil, "do not submit long captions")
        model.caption = "Lunch"
        let request = model.beginSubmission()!
        precondition(model.beginSubmission() == nil, "duplicate tap must not submit during an upload")
        precondition(model.beginPhotoLoad() == nil && model.beginKitchenPreview(a) == nil, "freeze inputs during upload")
        model.finishSubmission(UUID(), outcome: .posted)
        precondition(model.isSubmitting && !model.posted, "ignore stale publish completion")
        model.finishSubmission(request.submissionID, outcome: .uncertain)
        model.caption = "Changed on an obsolete binding"
        let retry = model.beginSubmission()!
        precondition(retry == request, "lost or cancelled response must retry the identical payload")
        var revoked = model
        revoked.finishSubmission(retry.submissionID, outcome: .unavailable)
        precondition(revoked.hasUncertainResult && !revoked.canSubmit && !revoked.canEdit,
                     "membership revoked after loss: stop retry but still warn that a meal may exist")
        var missing = model
        missing.finishSubmission(retry.submissionID, outcome: .recipeMissing)
        precondition(!missing.hasUncertainResult && missing.canEdit && missing.recipe == nil && missing.kitchenID == nil,
                     "a missing recipe must allow a new choice")
        model.finishSubmission(retry.submissionID, outcome: .recipeChanged)
        precondition(model.submission == nil && model.beginSubmission() == nil, "a new public preview needs fresh confirmation")
        let refreshedRecipe = model.beginKitchenPreview(b)!
        model.finishKitchenPreview(refreshedRecipe, fields: changed)
        precondition(model.submission == nil, "a refreshed preview must not post itself")
        let confirmedAgain = model.beginSubmission()!
        precondition(confirmedAgain.submissionID != request.submissionID && confirmedAgain.recipe.preview == changed)
        model.finishSubmission(confirmedAgain.submissionID, outcome: .posted)
        precondition(model.posted && model.beginSubmission() == nil, "a successful post cannot repeat")

        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let kitchen = try JSONSerialization.jsonObject(with: encoder.encode(request)) as! [String: Any]
        precondition(Set(kitchen.keys) == ["submission_id", "kitchen_recipe_id", "confirmed_recipe", "photo", "caption"])
        precondition(kitchen["photo"] as? String == photo.base64EncodedString())
        precondition(kitchen["kitchen_recipe_id"] as? String == b.uuidString)
        var shared = MealComposerState(shared: .shared(a, first))
        precondition(shared.beginSubmission() == nil, "shared recipe alone cannot post")
        let sharedPhoto = shared.beginPhotoLoad()!
        shared.finishPhotoLoad(sharedPhoto, data: photo)
        let linked = try JSONSerialization.jsonObject(with: encoder.encode(shared.beginSubmission()!)) as! [String: Any]
        precondition(Set(linked.keys) == ["submission_id", "shared_recipe_id", "photo"])
        let response = try JSONDecoder().decode(MealPublishResponse.self, from: Data("{\"meal_id\":\"\(a)\"}".utf8))
        precondition(response.mealID == a, "decode the API success response without key conversion")
        print("Meal composer: cancellation, stale completions, explicit confirmation, duplicate taps, immutable retry, and both wire formats passed")
    }
}
