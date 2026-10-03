import Foundation
import Testing
@testable import Uni

struct RecipeDetailsTests {
    @Test func source_title_prefers_the_site_name() {
        #expect(RecipeDetails.sourceTitle(name: " Serious Eats ", url: URL(string: "https://www.seriouseats.com/x")!) == "Serious Eats")
    }

    @Test func source_title_falls_back_to_the_host() {
        #expect(RecipeDetails.sourceTitle(name: nil, url: URL(string: "https://www.seriouseats.com/x")!) == "www.seriouseats.com")
    }

    @Test func blank_site_name_falls_back_to_the_host() {
        #expect(RecipeDetails.sourceTitle(name: "  ", url: URL(string: "https://example.com")!) == "example.com")
    }

    @Test func reads_a_timestamp_with_fractional_seconds() {
        #expect(RecipeDetails.date(from: "2026-09-13T08:30:00.123456+00:00") != nil)
    }

    @Test func reads_a_timestamp_without_fractional_seconds() {
        let date = RecipeDetails.date(from: "2026-09-13T00:00:00Z")

        #expect(date == ISO8601DateFormatter().date(from: "2026-09-13T00:00:00Z"))
    }

    @Test func malformed_timestamp_has_no_date() {
        #expect(RecipeDetails.date(from: "yesterday") == nil)
    }
}
