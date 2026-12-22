import Foundation
import Observation

/// Uses the normal Auth client in production; injectable for synthetic, offline tests.
@MainActor
@Observable
final class EmailSignInModel {
    var email = ""
    var password = ""
    private(set) var isSubmitting = false
    private(set) var errorMessage: String?

    var canSubmit: Bool {
        !isSubmitting
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty
    }

    func submit(using signIn: (String, String) async throws -> Void) async -> Bool {
        guard canSubmit else { return false }
        let submittedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let submittedPassword = password
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            try await signIn(submittedEmail, submittedPassword)
            password = ""
            return true
        } catch {
            // Do not expose server details or credentials, or imply an account exists.
            errorMessage = "Could not sign in. Check your email and password, check your connection, and try again."
            return false
        }
    }
}
