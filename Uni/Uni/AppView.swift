import Supabase
import SwiftUI

nonisolated func isUsableSession(present: Bool, expired: Bool) -> Bool {
    present && !expired
}

struct AppView: View {
    @State private var accountID: UUID?
    @State private var socialAccountID: UUID?
    @Environment(\.scenePhase) private var scenePhase
    /// False until the first auth event says whether a session exists.
    @State private var hasCheckedSession = false
    /// Reduce Motion skips the launch animation entirely.
    @State private var isLaunching = !UIAccessibility.isReduceMotionEnabled
    @State private var launchTarget: CGRect?

    var body: some View {
        Group {
            if let accountID {
                MainTabView()
                    .id(accountID)
                    .environment(\.eligibleSocialAccountID, socialAccessAccount == socialAccountID ? socialAccountID : nil)
            } else {
                AuthView()
            }
        }
        .environment(\.isLaunching, isLaunching)
        .onPreferenceChange(LaunchMascotFrameKey.self) { launchTarget = $0 }
        .task(id: socialAccessAccount) { [account = socialAccessAccount] in
            guard let account else { return }
            while !Task.isCancelled {
                let eligible = (try? await SocialFeedClient.isEligible(account: account)) == true
                guard !Task.isCancelled, account == socialAccessAccount else { return }
                socialAccountID = eligible ? account : nil
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
        .onChange(of: socialAccessAccount) { socialAccountID = nil }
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
                    if let session = state.session, isUsableSession(present: true, expired: session.isExpired) {
                        accountID = session.user.id
                        SharedImportAuth.store(
                            accessToken: session.accessToken,
                            expiresAt: session.expiresAt
                        )
                    } else {
                        accountID = nil
                        SharedImportAuth.clear()
                    }
                case .signedOut:
                    accountID = nil
                    SharedImportAuth.clear()
                default:
                    break
                }
            }
        }
    }

    private var socialAccessAccount: UUID? {
        guard scenePhase == .active, SocialFeedAvailability.isEnabled else { return nil }
        return accountID
    }
}
