import Supabase
import SwiftUI

nonisolated func isUsableSession(present: Bool, expired: Bool) -> Bool {
    present && !expired
}

struct AppView: View {
    @State private var isAuthenticated = false

    var body: some View {
        Group {
            if isAuthenticated {
                MainTabView()
            } else {
                AuthView()
            }
        }
        .task {
            for await state in supabase.auth.authStateChanges {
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
    }
}
