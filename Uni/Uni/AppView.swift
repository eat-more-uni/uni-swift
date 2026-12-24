import Supabase
import SwiftUI

nonisolated func isUsableSession(present: Bool, expired: Bool) -> Bool {
    present && !expired
}

struct AppView: View {
    @State private var accountID: UUID?
    @State private var membership = SocialMembership(services: .live)
    @State private var invites = SocialInviteInbox()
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
                    .environment(\.eligibleSocialAccountID, membership.eligibleAccountID)
                    .environment(\.socialMembership, membership)
                    .environment(invites)
            } else {
                AuthView()
            }
        }
        .environment(\.isLaunching, isLaunching)
        .onPreferenceChange(LaunchMascotFrameKey.self) { launchTarget = $0 }
        .task(id: socialAccessAccount) { [account = socialAccessAccount] in
            membership.transition(to: account)
            guard let account else { return }
            await membership.monitor(account: account)
        }
        .onOpenURL { invites.receive($0) }
        .modifier(SocialInvitePresenter(invites: invites, account: accountID, eligibleAccount: membership.eligibleAccountID))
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
        guard scenePhase != .background, SocialFeedAvailability.isEnabled else { return nil }
        return accountID
    }
}
