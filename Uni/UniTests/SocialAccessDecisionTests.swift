import Foundation
import Testing
@testable import Uni

struct SocialAccessDecisionTests {
    private func decision(_ json: String) throws -> SocialAccessDecision {
        try JSONDecoder().decode(SocialAccessDecision.self, from: Data(json.utf8))
    }

    @Test func onlyEligibleGrantsAccess() throws {
        #expect(try decision(#"{"status":"eligible","rules_version":1}"#).grantsAccess)
        for status in ["needs_enrollment", "signed_out", "disabled", "staged_out", "suspended", "something_new"] {
            #expect(try !decision(#"{"status":"\#(status)"}"#).grantsAccess)
        }
    }

    @Test func ignoresFieldsItDoesNotUse() throws {
        #expect(try decision(#"{"status":"needs_enrollment","rules_version":3,"extra":true}"#).status == "needs_enrollment")
    }

    @Test func aResponseWithoutAStatusDoesNotDecode() {
        #expect(throws: DecodingError.self) { try decision(#"{"rules_version":1}"#) }
    }
}
