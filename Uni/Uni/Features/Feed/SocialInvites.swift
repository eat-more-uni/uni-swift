import Foundation
import Observation
import SwiftUI

nonisolated struct SocialInviteLink: Decodable, Equatable, Sendable {
    let token: String
    let expiresAt: Date

    var url: URL { URL(string: "uni://invite/\(token)")! }

    enum CodingKeys: String, CodingKey {
        case token
        case expiresAt = "expires_at"
    }
}

nonisolated struct SocialInviter: Decodable, Equatable, Sendable {
    let handle: String
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case handle
        case displayName = "display_name"
    }
}

nonisolated struct SocialInviteOutcome: Decodable, Equatable, Sendable {
    let state: SocialRelationshipState
    let handle: String
}

struct SocialInviteServices {
    let create: (UUID) async throws -> SocialInviteLink
    let preview: (UUID, String) async throws -> SocialInviter?
    let redeem: (UUID, String) async throws -> SocialInviteOutcome
}

extension EnvironmentValues {
    @Entry var socialInviteServices: SocialInviteServices = .live
}

extension SocialInviteInbox {
    var pendingToken: String? {
        pendingURL.map { String($0.path.dropFirst()) }
    }
}

@Observable
final class SocialInviteSender {
    let account: UUID
    private let services: SocialInviteServices
    private(set) var link: SocialInviteLink?
    private(set) var message: String?
    private(set) var isWorking = false

    init(account: UUID, services: SocialInviteServices) {
        self.account = account
        self.services = services
    }

    func create() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        message = nil
        do {
            link = try await services.create(account)
        } catch {
            link = nil
            message = (error as? SocialRelationshipError) == .rateLimited
                ? "You have too many open invites. Wait for one to expire."
                : "Couldn’t make an invite. Try again."
        }
    }
}

@Observable
final class SocialInviteAcceptance {
    enum Phase: Equatable {
        case loading
        case ready(SocialInviter)
        case sending(SocialInviter)
        case requested(handle: String)
        case alreadyRequestedYou(handle: String)
        case alreadyFriends(handle: String)
        case unavailable
        case failed(SocialInviter?)
    }

    let account: UUID
    let token: String
    private let services: SocialInviteServices
    private(set) var phase = Phase.loading

    init(account: UUID, token: String, services: SocialInviteServices) {
        self.account = account
        self.token = token
        self.services = services
    }

    func load() async {
        phase = .loading
        do {
            if let inviter = try await services.preview(account, token) {
                phase = .ready(inviter)
            } else {
                phase = .unavailable
            }
        } catch {
            phase = .failed(nil)
        }
    }

    func accept() async {
        let inviter: SocialInviter
        switch phase {
        case .ready(let current), .failed(let current?): inviter = current
        default: return
        }
        phase = .sending(inviter)
        do {
            let outcome = try await services.redeem(account, token)
            switch outcome.state {
            case .friends: phase = .alreadyFriends(handle: outcome.handle)
            case .incoming: phase = .alreadyRequestedYou(handle: outcome.handle)
            default: phase = .requested(handle: outcome.handle)
            }
        } catch let error as SocialRelationshipError where error == .unavailable {
            phase = .unavailable
        } catch {
            phase = .failed(inviter)
        }
    }
}

struct SocialInviteAcceptView: View {
    let acceptance: SocialInviteAcceptance
    let dismiss: () -> Void

    private var isSending: Bool {
        if case .sending = acceptance.phase { true } else { false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            switch acceptance.phase {
            case .loading:
                ProgressView().accessibilityIdentifier("social-invite-loading")
            case .ready(let inviter), .sending(let inviter):
                Text("@\(inviter.handle) invited you to Uni").uniText(UniFont.section)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("social-invite-title")
                Text("Accepting sends @\(inviter.handle) a friend request. You become friends once they confirm.")
                    .uniText(UniFont.bodySmall)
                UniTextButton("Accept @\(inviter.handle)’s invite") { Task { await acceptance.accept() } }
                    .disabled(isSending)
                    .accessibilityIdentifier("social-invite-accept")
                UniTextButton("Not now", action: dismiss).accessibilityIdentifier("social-invite-cancel")
            case .requested(let handle):
                Text("Request sent to @\(handle)").uniText(UniFont.section)
                    .accessibilityIdentifier("social-invite-requested")
                Text("You’ll see their meals once they confirm.").uniText(UniFont.bodySmall)
                UniTextButton("Done", action: dismiss).accessibilityIdentifier("social-invite-done")
            case .alreadyRequestedYou(let handle):
                Text("@\(handle) already sent you a request").uniText(UniFont.section)
                    .accessibilityIdentifier("social-invite-incoming")
                Text("Open Requests under Friends to accept it.").uniText(UniFont.bodySmall)
                UniTextButton("Done", action: dismiss).accessibilityIdentifier("social-invite-done")
            case .alreadyFriends(let handle):
                Text("You and @\(handle) are already friends").uniText(UniFont.section)
                    .accessibilityIdentifier("social-invite-friends")
                UniTextButton("Done", action: dismiss).accessibilityIdentifier("social-invite-done")
            case .unavailable:
                Text("This invite isn’t available").uniText(UniFont.section)
                    .accessibilityIdentifier("social-invite-unavailable")
                Text("It may have expired or been used. Ask for a new link, or search their exact handle under Friends.")
                    .uniText(UniFont.bodySmall)
                UniTextButton("Done", action: dismiss).accessibilityIdentifier("social-invite-done")
            case .failed(let inviter):
                Text("Couldn’t reach Uni. Try again.").uniText(UniFont.body)
                    .accessibilityIdentifier("social-invite-failed")
                UniTextButton("Try again") {
                    Task { if inviter == nil { await acceptance.load() } else { await acceptance.accept() } }
                }
                .accessibilityIdentifier("social-invite-retry")
                UniTextButton("Not now", action: dismiss).accessibilityIdentifier("social-invite-cancel")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UniSpace.s4)
        .task { if acceptance.phase == .loading { await acceptance.load() } }
    }
}

struct SocialInviteSection: View {
    let sender: SocialInviteSender

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("Invite a friend").uniText(UniFont.section).accessibilityAddTraits(.isHeader)
            Text("Send a one-time link by Messages. Uni never reads your contacts.").uniText(UniFont.bodySmall)
            if let link = sender.link {
                ShareLink(item: link.url, message: Text("Join me on Uni. This link works once and expires in 7 days.")) {
                    Text("Send in Messages")
                }
                .accessibilityIdentifier("social-invite-share")
            } else {
                UniTextButton("Make an invite link") { Task { await sender.create() } }
                    .disabled(sender.isWorking)
                    .accessibilityIdentifier("social-invite-create")
            }
            if let message = sender.message {
                Text(message).uniText(UniFont.bodySmall).accessibilityIdentifier("social-invite-message")
            }
        }
    }
}

extension SocialInviteAcceptance: Identifiable {
    var id: String { "\(account)/\(token)" }
}

@MainActor
@Observable
final class SocialInvitePresentation {
    private let inbox: SocialInviteInbox
    private(set) var acceptance: SocialInviteAcceptance?

    init(inbox: SocialInviteInbox) {
        self.inbox = inbox
    }

    func sync(account: UUID?, eligibleAccount: UUID?, services: SocialInviteServices) {
        guard let account, account == eligibleAccount, let token = inbox.pendingToken else {
            acceptance = nil
            return
        }
        if acceptance?.account == account, acceptance?.token == token { return }
        acceptance = SocialInviteAcceptance(account: account, token: token, services: services)
    }

    func finish() {
        guard acceptance != nil else { return }
        acceptance = nil
        if let url = inbox.pendingURL { inbox.clear(url) }
    }
}

struct SocialInvitePresenter: ViewModifier {
    let invites: SocialInviteInbox
    let account: UUID?
    let eligibleAccount: UUID?
    @Environment(\.socialInviteServices) private var services
    @State private var presentation: SocialInvitePresentation

    init(invites: SocialInviteInbox, account: UUID?, eligibleAccount: UUID?) {
        self.invites = invites
        self.account = account
        self.eligibleAccount = eligibleAccount
        _presentation = State(initialValue: SocialInvitePresentation(inbox: invites))
    }

    private struct Request: Equatable {
        let account: UUID?
        let eligibleAccount: UUID?
        let pending: URL?
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: Request(account: account, eligibleAccount: eligibleAccount, pending: invites.pendingURL), initial: true) {
                presentation.sync(account: account, eligibleAccount: eligibleAccount, services: services)
            }
            .uniPanel(
                item: Binding(
                    get: { presentation.acceptance },
                    set: { if $0 == nil { presentation.finish() } }
                ),
                title: { _ in nil }
            ) { acceptance, _ in
                SocialInviteAcceptView(acceptance: acceptance) { presentation.finish() }
            }
    }
}
