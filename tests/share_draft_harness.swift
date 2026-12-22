// Pure Foundation payload test; NOT a build of the extension or its UI.
import Foundation

// SHARED_RECIPE

struct SharePayloadHarness {
// RECIPE_BODY

    static func encode(_ recipe: SharedRecipe) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(RecipeBody(recipe: recipe))
    }
}

@main
struct ShareDraftTests {
    static func main() throws {
        for complete in [false, true] {
            let recipe = SharedRecipe(
                sourceURL: "https://www.instagram.com/p/synthetic-fixture/",
                sourceName: "Synthetic fixture",
                title: complete ? "Toast" : nil,
                ingredients: complete ? [.init(text: "Bread", quantity: "1", unit: "slice")] : [],
                instructions: complete ? ["Toast the bread."] : [],
                imageURL: nil,
                notes: "Review before publishing.",
                warnings: complete ? [] : ["missing_title"]
            )
            let body = try JSONSerialization.jsonObject(with: SharePayloadHarness.encode(recipe)) as! [String: Any]
            guard body["status"] as? String == "draft",
                  body["source_url"] as? String == recipe.sourceURL,
                  body["notes"] as? String == recipe.notes,
                  (body["ingredients"] as? [[String: Any]])?.count == recipe.ingredients.count,
                  (body["instructions"] as? [[String: Any]])?.count == recipe.instructions.count
            else {
                print("FAIL: \(complete ? "complete" : "incomplete") extraction must encode a draft and preserve content")
                exit(1)
            }
            print("PASS: \(complete ? "complete" : "incomplete") extraction encodes a draft and preserves content")
        }
        let expected: [(Int, ShareSaveOutcome)] = [
            (200, .saved), (201, .saved), (401, .signInRequired), (400, .rejected), (422, .rejected),
            (404, .rejected), (500, .unknown), (502, .unknown), (504, .unknown), (302, .unknown),
        ]
        for (status, outcome) in expected {
            guard ShareSaveOutcome.classify(statusCode: status) == outcome else {
                print("FAIL: status \(status) must classify as \(outcome); a blind retry after an ambiguous create would duplicate the draft")
                exit(1)
            }
        }
        print("PASS: only 4xx rejections are safe to retry; 5xx and unexpected statuses leave the save outcome unknown")
        print("RESULT: 2 payload cases and \(expected.count) status classifications passed; no network, no iOS build")
    }
}
