import AuthenticationServices
import CryptoKit
import GoogleSignIn
import Supabase
import SwiftUI
import UIKit

struct AuthView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isLaunching) private var isLaunching
    @State private var isLoading = false
    @State private var authError: Error?
    @State private var showsEmailSignIn = false
    @State private var appleNonce: String?
    @State private var mascotCue: UniMascotCue?

    var body: some View {
        ZStack {
            UniColor.canvas
                .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                UniMascot(size: 96, activity: isLoading ? .thinking : .idle, entrance: isLaunching ? nil : .wave, cue: mascotCue)
                    .opacity(isLaunching ? 0 : 1)
                    .launchMascotTarget()

                Spacer()

                VStack(spacing: 16) {
                    #if DEBUG && targetEnvironment(simulator)
                    Button("Continue locally") {
                        localSignInButtonTapped()
                    }
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? .black : .white)
                    .frame(width: 312, height: 48)
                    .background(
                        colorScheme == .dark ? Color.white : Color.black,
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                    .disabled(isLoading)
                    .opacity(isLoading ? 0.5 : 1)
                    .accessibilityIdentifier("local-sign-in")
                    #endif

                    SignInWithAppleButton(.signIn) { request in
                        let nonce = UUID().uuidString
                        appleNonce = nonce
                        request.requestedScopes = [.fullName, .email]
                        request.nonce = appleIDTokenNonce(nonce)
                    } onCompletion: { authorization in
                        appleSignInCompleted(authorization)
                    }
                    .id(colorScheme)
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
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

                    Button("Sign in with email") {
                        authError = nil
                        showsEmailSignIn = true
                    }
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 312, height: 48)
                    .disabled(isLoading)
                    .accessibilityIdentifier("email-sign-in")
                }

                if isLoading {
                    ProgressView()
                } else if let authError {
                    Text(authError.localizedDescription)
                        .foregroundStyle(UniColor.destructive)
                        .multilineTextAlignment(.center)
                }

                Spacer()
                    .frame(height: 24)
            }
            .padding()
        }
        .onChange(of: authError != nil) { _, failed in
            if failed {
                mascotCue = UniMascotCue(.retry)
            }
        }
        .sheet(isPresented: $showsEmailSignIn) {
            EmailSignInView()
        }
        .onOpenURL { url in
            _ = GIDSignIn.sharedInstance.handle(url)
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    private func localSignInButtonTapped() {
        Task {
            isLoading = true
            defer { isLoading = false }

            do {
                authError = nil
                _ = try await supabase.auth.signInAnonymously()
            } catch {
                authError = error
            }
        }
    }
    #endif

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

private struct GoogleSignInButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image("GoogleLogo")
                    .resizable()
                    .frame(width: 18, height: 18)

                Text("Sign in with Google")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? .black : .white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                colorScheme == .dark ? Color.white : Color.black,
                in: RoundedRectangle(cornerRadius: 6)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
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
