import SwiftUI

struct SocialPeerActions: View {
    let peer: SocialPeer
    let relationships: SocialRelationships
    var remove: (() -> Void)?

    var body: some View {
        HStack(spacing: UniSpace.s2) {
            switch peer.state {
            case .none:
                action("Add friend", .request, id: "social-add")
            case .outgoing:
                Text("Requested").uniText(UniFont.bodySmall)
                    .accessibilityIdentifier("social-requested")
                action("Cancel request", .cancel, id: "social-cancel")
            case .incoming:
                action("Accept", .accept, id: "social-accept")
                action("Decline", .decline, id: "social-decline")
            case .friends:
                Text("Friends").uniText(UniFont.bodySmall)
                    .accessibilityIdentifier("social-friends-state")
                if let remove {
                    UniTextButton("Remove", action: remove)
                        .accessibilityIdentifier("social-remove")
                }
            case .blocked:
                EmptyView()
            }
        }
        .disabled(relationships.isWorking)
    }

    private func action(_ title: String, _ action: SocialRelationshipAction, id: String) -> some View {
        UniTextButton(title) { Task { await relationships.perform(action, on: peer) } }
            .accessibilityIdentifier(id)
    }
}

struct SocialPeerRow: View {
    let peer: SocialPeer
    let relationships: SocialRelationships
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            NavigationLink {
                SocialCookProfileView(peer: peer, relationships: relationships)
            } label: {
                HStack(spacing: UniSpace.s3) {
                    SocialRemoteAvatar(name: peer.displayName, path: peer.avatarPath, load: relationships.loadAvatar)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: UniSpace.s1) {
                        Text(peer.displayName).uniText(UniFont.body)
                        Text("@\(peer.handle)").uniText(UniFont.bodySmall)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(peer.displayName)
            SocialPeerActions(peer: peer, relationships: relationships, remove: remove)
        }
        .padding(UniSpace.s3)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("social-peer-\(peer.handle)")
    }
}

struct SocialFriendsView: View {
    let relationships: SocialRelationships
    @Environment(\.socialInviteServices) private var inviteServices
    @State private var handle = ""
    @State private var removing: SocialPeer?
    @State private var sender: SocialInviteSender?

    var body: some View {
        UniScreen("Friends", showsBack: true) {
            ScrollView {
                VStack(alignment: .leading, spacing: UniSpace.s4) {
                    TextField("Exact @handle", text: $handle)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { Task { await relationships.search(handle: handle) } }
                        .onChange(of: handle) { relationships.clearSearch() }
                        .padding(UniSpace.s3)
                        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
                        .accessibilityIdentifier("social-handle-field")
                    if let sender {
                        SocialInviteSection(sender: sender)
                    }
                    if let found = relationships.found {
                        row(found)
                    }
                    if let message = relationships.message {
                        Text(message).uniText(UniFont.bodySmall)
                            .accessibilityIdentifier("social-relationship-message")
                    }
                    section("Requests", relationships.incoming, more: relationships.incomingNextOffset != nil,
                            kind: .incoming, empty: "No pending requests.")
                    section("Friends", relationships.friends, more: relationships.friendsNextOffset != nil,
                            kind: .friends, empty: "No friends yet.")
                }
                .padding(UniSpace.s4)
            }
        }
        .task {
            sender = SocialInviteSender(account: relationships.account, services: inviteServices)
            await relationships.refresh()
        }
        .uniConfirm(
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            title: "Remove \(removing?.displayName ?? "") from friends?",
            choice: .destructive("Remove friend") { [removing] in
                guard let removing else { return }
                Task { await relationships.perform(.remove, on: removing) }
            }
        )
    }

    private func row(_ peer: SocialPeer) -> some View {
        SocialPeerRow(peer: peer, relationships: relationships) { removing = peer }
    }

    private func section(
        _ title: String, _ peers: [SocialPeer], more: Bool, kind: SocialConnectionKind, empty: String
    ) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("\(title) \(peers.count)\(more ? "+" : "")").uniText(UniFont.section).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("social-section-\(title.lowercased())")
            if peers.isEmpty {
                Text(empty).uniText(UniFont.bodySmall)
            }
            ForEach(peers) { row($0) }
            if more {
                UniTextButton("Load more") { Task { await relationships.loadMore(kind) } }
                    .disabled(relationships.isPaging)
                    .accessibilityIdentifier("social-more-\(title.lowercased())")
            }
        }
    }
}

struct SocialCookProfileView: View {
    let peer: SocialPeer
    let relationships: SocialRelationships
    @State private var confirmsRemoval = false

    private var current: SocialPeer {
        relationships.found.flatMap { $0.id == peer.id ? $0 : nil }
            ?? relationships.friends.first { $0.id == peer.id }
            ?? relationships.incoming.first { $0.id == peer.id }
            ?? relationships.settled[peer.id]
            ?? peer
    }

    var body: some View {
        UniScreen("Cook profile", showsBack: true, trailing: { menu }) {
            ScrollView {
                VStack(alignment: .leading, spacing: UniSpace.s4) {
                    SocialProfileHeader(
                        name: current.displayName, handle: current.handle, avatarPath: current.avatarPath,
                        loadAvatar: relationships.loadAvatar
                    )
                    if current.state == .blocked {
                        Text("This profile isn’t available.").uniText(UniFont.body)
                            .accessibilityIdentifier("social-cook-unavailable")
                    } else {
                        SocialPeerActions(peer: current, relationships: relationships)
                        SocialProfileSegments(cook: current.cook)
                    }
                }
                .padding(UniSpace.s4)
            }
        }
        .uniConfirm(
            isPresented: $confirmsRemoval,
            title: "Remove \(current.displayName) from friends?",
            choice: .destructive("Remove friend") {
                Task { await relationships.perform(.remove, on: current) }
            }
        )
    }

    @ViewBuilder private var menu: some View {
        if current.state == .friends {
            UniIconMenu("More", systemImage: "ellipsis.circle") {
                Button("Remove friend", role: .destructive) { confirmsRemoval = true }
                    .accessibilityIdentifier("social-menu-remove")
            }
            .accessibilityIdentifier("social-cook-menu")
        }
    }
}

struct SocialFriendsEntry: View {
    let relationships: SocialRelationships

    var body: some View {
        NavigationLink {
            SocialAccessBoundary { SocialFriendsView(relationships: relationships) }
        } label: {
            HStack {
                SocialProfileRow(title: "Friends", icon: "person.2")
                if relationships.incomingCount > 0 {
                    Text("\(relationships.incomingCount)")
                        .uniText(UniFont.bodySmall)
                        .accessibilityIdentifier("social-requests-badge")
                        .accessibilityLabel("\(relationships.incomingCount) pending requests")
                }
            }
        }
        .accessibilityIdentifier("social-friends-entry")
        .task { await relationships.refresh() }
    }
}

struct SocialFriendsHost: View {
    @State private var relationships: SocialRelationships

    init(account: UUID, services: SocialRelationshipServices, loadAvatar: @escaping (String) async throws -> Data) {
        _relationships = State(initialValue: SocialRelationships(
            account: account, services: services, loadAvatar: loadAvatar
        ))
    }

    var body: some View { SocialFriendsEntry(relationships: relationships) }
}
