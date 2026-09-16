import AuthenticationServices
import CryptoKit
import GoogleSignIn
import Supabase
import SwiftUI
import UIKit

struct AuthView: View {
    @State private var email = ""
    @State private var isLoading = false
    @State private var result: Result<Void, Error>?
    @State private var appleNonce: String?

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
                SignInWithAppleButton(.signIn) { request in
                    let nonce = UUID().uuidString
                    appleNonce = nonce
                    request.requestedScopes = [.fullName, .email]
                    request.nonce = appleIDTokenNonce(nonce)
                } onCompletion: { authorization in
                    appleSignInCompleted(authorization)
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 44)
                .disabled(isLoading)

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

    private func appleSignInCompleted(
        _ authorizationResult: Result<ASAuthorization, Error>
    ) {
        let nonce = appleNonce
        appleNonce = nil

        Task {
            isLoading = true
            defer { isLoading = false }

            do {
                let authorization = try authorizationResult.get()
                guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                    throw AppleSignInError.invalidCredential
                }
                guard let nonce else {
                    throw AppleSignInError.missingNonce
                }
                guard
                    let tokenData = credential.identityToken,
                    let idToken = String(data: tokenData, encoding: .utf8)
                else {
                    throw AppleSignInError.missingIDToken
                }

                try await supabase.auth.signInWithIdToken(
                    credentials: appleCredentials(idToken: idToken, nonce: nonce)
                )

                if let fullName = appleFullName(credential.fullName) {
                    try await supabase.auth.update(
                        user: .init(data: ["full_name": .string(fullName)])
                    )
                }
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

private enum AppleSignInError: LocalizedError {
    case invalidCredential
    case missingIDToken
    case missingNonce

    var errorDescription: String? {
        switch self {
        case .invalidCredential:
            "Apple returned an invalid credential."
        case .missingIDToken:
            "Apple did not return an ID token."
        case .missingNonce:
            "Apple sign-in could not verify the request."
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

func appleCredentials(idToken: String, nonce: String) -> OpenIDConnectCredentials {
    .init(provider: .apple, idToken: idToken, nonce: nonce)
}

func appleIDTokenNonce(_ rawNonce: String) -> String {
    SHA256.hash(data: Data(rawNonce.utf8))
        .map { String(format: "%02x", $0) }
        .joined()
}

func appleFullName(_ components: PersonNameComponents?) -> String? {
    guard let components else {
        return nil
    }

    let fullName = components.formatted()
    return fullName.isEmpty ? nil : fullName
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
