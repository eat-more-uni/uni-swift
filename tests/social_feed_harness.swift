import Foundation

@main
struct SocialFeedHarness {
    static func main() throws {
        let fixture = """
        {
          "id": "50000000-0000-0000-0000-000000000001", "caption": null,
          "photo_path": "50000000-0000-0000-0000-000000000001.jpg", "photo_ratio": 0.75,
          "cook": { "id": "30000000-0000-0000-0000-000000000001", "handle": "cook_a", "display_name": "Cook A" },
          "recipe": { "id": "40000000-0000-0000-0000-000000000001", "title": "Salad" }
        }
        """
        func meal(_ post: Int, for recipe: Int) throws -> SocialMeal {
            let json = fixture
                .replacingOccurrences(of: "50000000-0000-0000-0000-000000000001", with: String(format: "50000000-0000-0000-0000-%012d", post))
                .replacingOccurrences(of: "40000000-0000-0000-0000-000000000001", with: String(format: "40000000-0000-0000-0000-%012d", recipe))
            return try JSONDecoder().decode(SocialMeal.self, from: Data(json.utf8))
        }
        func expect(_ condition: Bool, _ name: String) {
            guard condition else { fatalError("FAIL: \(name)") }
            print("PASS: \(name)")
        }
        let sample = try meal(1, for: 1)
        expect(sample.cook.displayName == "Cook A" && sample.photoRatio == 0.75 && sample.caption == nil,
               "production model reads an optional-caption public meal payload")

        let early = try (1...8).map { try meal($0, for: $0) }
        let short = SocialFeedSection(meals: early)
        expect(short.recommendations.isEmpty && short.leadingMeals == early && short.remainingMeals.isEmpty,
               "short feeds stay a single meal gallery")

        let repeated = try (1...10).map { try meal($0, for: $0 % 2) }
        let tooFew = SocialFeedSection(meals: repeated)
        expect(tooFew.recommendations.isEmpty && tooFew.leadingMeals == repeated,
               "many posts of too few distinct recipes do not fill a shelf with duplicates")

        let candidates = try [meal(9, for: 1)] + (10...13).map { try meal($0, for: $0) }
        let rows = early + candidates
        let oneRow = SocialFeedSection(meals: rows)
        expect(oneRow.recommendations == Array(candidates[1...3]), "a sparse row skips recipes already shown above it")
        expect(oneRow.leadingMeals + oneRow.remainingMeals == rows && oneRow.leadingMeals.count == 8,
               "a shelf is inserted without reordering or removing posts")

        let later = try (9...22).map { try meal($0, for: 9 + ($0 - 9) / 2) }
        let twoRows = SocialFeedSection(meals: early + later)
        expect(twoRows.recommendations == [0, 2, 4, 6, 8, 10].map { later[$0] },
               "a full shelf uses six distinct originals and their newest photo")
        expect(SocialRefreshFailure.keepsPreviousContent(URLError(.notConnectedToInternet)),
               "an interrupted refresh can keep an already-loaded gallery")
        expect(!SocialRefreshFailure.keepsPreviousContent(URLError(.badServerResponse)),
               "a server rejection is not treated as offline content")

        let sharedJSON = """
        {"id":"40000000-0000-0000-0000-000000000001","title":"Lemon salad",
         "ingredients":["½ lemon","1 cup greens","½ lemon"],
         "instructions":["Toss the greens.","Add lemon."],
         "cook":{"id":"30000000-0000-0000-0000-000000000001","handle":"cook_a","display_name":"Cook A"}}
        """
        let original = try JSONDecoder().decode(SharedRecipe.self, from: Data(sharedJSON.utf8))
        let first = original.makeKitchenDraft()
        let second = original.makeKitchenDraft()
        expect(first.title == original.title && first.ingredients.map(\.text) == original.ingredients
            && first.instructions.map(\.text) == original.instructions,
               "a copy preserves the title and ordered text, including duplicate ingredient lines")
        expect(first.status == .draft && first.sourceURL == nil && first.sourceName == nil
            && first.notes == nil && first.tags.isEmpty && first.instructions.allSatisfy { $0.annotations.isEmpty },
               "a copy starts as an unsaved draft without invented metadata")
        let ids = first.ingredients.map(\.id) + first.instructions.map(\.id)
        let otherIDs = second.ingredients.map(\.id) + second.instructions.map(\.id)
        expect(Set(ids).count == ids.count && !ids.contains(original.id) && Set(ids).isDisjoint(with: otherIDs),
               "each draft gets independent ingredient and instruction identities")
        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as? [String: Any]
        expect(payload?["status"] as? String == "draft" && payload?["id"] == nil
            && payload?["userID"] == nil && payload?["version"] == nil,
               "the creation payload carries no original recipe identity, owner or version")
    }
}
