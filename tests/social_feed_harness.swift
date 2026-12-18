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

        let rows = try (1...11).map { try meal($0, for: $0 % 4) }
        let oneRow = SocialFeedSection(meals: rows)
        expect(oneRow.recommendations == Array(rows.prefix(3)), "four distinct recipes produce one sparse row")
        expect(oneRow.leadingMeals + oneRow.remainingMeals == rows && oneRow.leadingMeals.count == 8,
               "a shelf is inserted without reordering or removing posts")

        let moreRows = try (1...13).map { try meal($0, for: ($0 - 1) / 2) }
        let twoRows = SocialFeedSection(meals: moreRows)
        expect(twoRows.recommendations == [0, 2, 4, 6, 8, 10].map { moreRows[$0] },
               "a full shelf uses six distinct originals and their newest photo")
    }
}
