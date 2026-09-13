import CryptoKit
import GoogleSignIn
import Supabase
import SwiftUI
import UIKit

struct AuthView: View {
    @State private var email = ""
    @State private var isLoading = false
    @State private var result: Result<Void, Error>?

    var body: some View {
        Form {
            Section {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button("Sign in") {
                    signInButtonTapped()
                }

                if isLoading {
                    ProgressView()
                }
            }

            Section {
                Button("Sign in with Google") {
                    googleSignInButtonTapped()
                }
                .disabled(isLoading)
            }

            if let result {
                Section {
                    switch result {
                    case .success:
                        Text("Check your inbox.")
                    case .failure(let error):
                        Text(error.localizedDescription)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .onOpenURL { url in
            if GIDSignIn.sharedInstance.handle(url) {
                return
            }

            Task {
                do {
                    try await supabase.auth.session(from: url)
                } catch {
                    result = .failure(error)
                }
            }
        }
    }

    private func googleSignInButtonTapped() {
        Task {
            isLoading = true
            defer { isLoading = false }

            do {
                guard let presentingViewController else {
                    throw GoogleSignInError.missingPresentingViewController
                }

                let nonce = UUID().uuidString
                let signInResult = try await GIDSignIn.sharedInstance.signIn(
                    withPresenting: presentingViewController,
                    hint: nil,
                    additionalScopes: nil,
                    nonce: googleIDTokenNonce(nonce)
                )
                guard let idToken = signInResult.user.idToken?.tokenString else {
                    throw GoogleSignInError.missingIDToken
                }

                try await supabase.auth.signInWithIdToken(
                    credentials: googleCredentials(
                        idToken: idToken,
                        accessToken: signInResult.user.accessToken.tokenString,
                        nonce: nonce
                    )
                )
            } catch {
                result = .failure(error)
            }
        }
    }

    private var presentingViewController: UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController
    }

    private func signInButtonTapped() {
        Task {
            isLoading = true
            defer { isLoading = false }

            do {
                try await supabase.auth.signInWithOTP(
                    email: email,
                    redirectTo: URL(string: "uni://login-callback")
                )
                result = .success(())
            } catch {
                result = .failure(error)
            }
        }
    }
}

private enum GoogleSignInError: LocalizedError {
    case missingIDToken
    case missingPresentingViewController

    var errorDescription: String? {
        switch self {
        case .missingIDToken:
            "Google did not return an ID token."
        case .missingPresentingViewController:
            "Google sign-in could not open."
        }
    }
}

func googleCredentials(
    idToken: String,
    accessToken: String,
    nonce: String
) -> OpenIDConnectCredentials {
    .init(
        provider: .google,
        idToken: idToken,
        accessToken: accessToken,
        nonce: nonce
    )
}

func googleIDTokenNonce(_ rawNonce: String) -> String {
    SHA256.hash(data: Data(rawNonce.utf8))
        .map { String(format: "%02x", $0) }
        .joined()
}
