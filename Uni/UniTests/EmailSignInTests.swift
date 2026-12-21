import Foundation
import Testing
#if canImport(Uni)
@testable import Uni
#else
@testable import EmailSignInHarness
#endif

@MainActor
struct EmailSignInTests {
    private enum SyntheticFailure: Error { case invalidCredentials }

    @Test func blankFieldsDoNotCallAuth() async {
        let model = EmailSignInModel()
        var calls = 0
        #expect(!model.canSubmit)
        #expect(await !model.submit { _, _ in calls += 1 })
        model.email = "   \n"
        model.password = "synthetic password"
        #expect(!model.canSubmit)
        #expect(await !model.submit { _, _ in calls += 1 })
        model.email = "reviewer@example.invalid"
        model.password = ""
        #expect(!model.canSubmit)
        #expect(await !model.submit { _, _ in calls += 1 })
        #expect(calls == 0)
    }

    @Test func successfulExistingAccountPassesCredentialsAndClearsPassword() async {
        let model = EmailSignInModel()
        model.email = "  reviewer@example.invalid\n"
        model.password = "  synthetic password  "
        var calls = 0
        let succeeded = await model.submit { email, password in
            calls += 1
            #expect(email == "reviewer@example.invalid")
            #expect(password == "  synthetic password  ")
            #expect(model.isSubmitting)
            #expect(!model.canSubmit)
        }
        #expect(succeeded)
        #expect(calls == 1)
        #expect(model.password.isEmpty)
        #expect(!model.isSubmitting)
        #expect(model.errorMessage == nil)
    }

    @Test func invalidCredentialsAllowRetryAndClearStaleError() async {
        let model = EmailSignInModel()
        model.email = "reviewer@example.invalid"
        model.password = "synthetic incorrect password"
        #expect(await !model.submit { _, _ in throw SyntheticFailure.invalidCredentials })
        #expect(!model.isSubmitting)
        #expect(model.canSubmit)
        #expect(model.errorMessage != nil)
        #expect(!model.errorMessage!.contains(model.password))
        model.password = "synthetic corrected password"
        let retried = await model.submit { _, password in
            #expect(password == "synthetic corrected password")
            #expect(model.errorMessage == nil)
        }
        #expect(retried)
        #expect(model.errorMessage == nil)
        #expect(!model.isSubmitting)
    }

    @Test func pendingRequestBlocksDuplicateSubmission() async {
        let model = EmailSignInModel()
        model.email = "reviewer@example.invalid"
        model.password = "synthetic password"
        var finish: CheckedContinuation<Void, Never>?
        let task = Task { @MainActor in
            await model.submit { _, _ in
                await withCheckedContinuation { finish = $0 }
            }
        }
        while finish == nil { await Task.yield() }
        #expect(model.isSubmitting)
        #expect(!model.canSubmit)
        var duplicateCalls = 0
        #expect(await !model.submit { _, _ in duplicateCalls += 1 })
        #expect(duplicateCalls == 0)
        finish?.resume()
        #expect(await task.value)
        #expect(!model.isSubmitting)
    }
}
