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
                case .signedOut:
                    isAuthenticated = false
                default:
                    break
                }
            }
        }
    }
}
