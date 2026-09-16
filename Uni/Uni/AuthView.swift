import AuthenticationServices
import CryptoKit
import GoogleSignIn
import Supabase
import SwiftUI
import UIKit

struct AuthView: View {
    @State private var isLoading = false
    @State private var authError: Error?
    @State private var appleNonce: String?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                Image("UniLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 240)
                    .accessibilityLabel("Uni")

                Spacer()

                VStack(spacing: 16) {
                    SignInWithAppleButton(.signIn) { request in
                        let nonce = UUID().uuidString
                        appleNonce = nonce
                        request.requestedScopes = [.fullName, .email]
                        request.nonce = appleIDTokenNonce(nonce)
                    } onCompletion: { authorization in
                        appleSignInCompleted(authorization)
                    }
                    .signInWithAppleButtonStyle(.black)
                    .frame(width: 312, height: 48)
                    .disabled(isLoading)
                    .accessibilityLabel("Sign in with Apple")
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)

                    GoogleSignInButton(
                        isEnabled: !isLoading,
                        action: googleSignInButtonTapped
                    )
                    .frame(width: 312, height: 48)
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                }

                if isLoading {
                    ProgressView()
                } else if let authError {
                    Text(authError.localizedDescription)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Spacer()
                    .frame(height: 24)
            }
            .padding()
        }
        .onOpenURL { url in
            _ = GIDSignIn.sharedInstance.handle(url)
        }
    }

    private func googleSignInButtonTapped() {
        Task {
            isLoading = true
            defer { isLoading = false }

            do {
                authError = nil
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
                authError = error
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
                authError = nil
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
                authError = error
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
}

private struct GoogleSignInButton: UIViewRepresentable {
    let isEnabled: Bool
    let action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeUIView(context: Context) -> GIDSignInButton {
        let button = GIDSignInButton()
        button.style = .wide
        button.colorScheme = .light
        button.accessibilityLabel = "Sign in with Google"
        button.addTarget(
            context.coordinator,
            action: #selector(Coordinator.signIn),
            for: .touchUpInside
        )
        return button
    }

    func updateUIView(_ button: GIDSignInButton, context: Context) {
        button.isEnabled = isEnabled
    }

    final class Coordinator: NSObject {
        private let action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func signIn() {
            action()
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
