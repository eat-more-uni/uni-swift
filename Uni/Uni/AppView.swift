import Supabase
import SwiftUI

nonisolated func isUsableSession(present: Bool, expired: Bool) -> Bool {
    present && !expired
}

struct AppView: View {
    @State private var isAuthenticated = false
    /// False until the first auth event says whether a session exists.
    @State private var hasCheckedSession = false
    /// Reduce Motion skips the launch animation entirely.
    @State private var isLaunching = !UIAccessibility.isReduceMotionEnabled
    @State private var launchTarget: CGRect?

    var body: some View {
        #if UNI_PR_FIXTURE
        MainTabView()
        #else
        Group {
            if isAuthenticated {
                MainTabView()
            } else {
                AuthView()
            }
        }
        .environment(\.isLaunching, isLaunching)
        .onPreferenceChange(LaunchMascotFrameKey.self) { launchTarget = $0 }
        .overlay {
            if isLaunching {
                LaunchCover(isReady: hasCheckedSession, target: launchTarget) { isLaunching = false }
            }
        }
        .task {
            for await state in supabase.auth.authStateChanges {
                defer { hasCheckedSession = true }
                switch state.event {
                case .initialSession, .signedIn, .tokenRefreshed:
                    isAuthenticated = isUsableSession(
                        present: state.session != nil,
                        expired: state.session?.isExpired ?? true
                    )
                    if let session = state.session, !session.isExpired {
                        SharedImportAuth.store(
                            accessToken: session.accessToken,
                            expiresAt: session.expiresAt
                        )
                    } else {
                        SharedImportAuth.clear()
                    }
                case .signedOut:
                    isAuthenticated = false
                    SharedImportAuth.clear()
                default:
                    break
                }
            }
        }
        #endif
    }
}
