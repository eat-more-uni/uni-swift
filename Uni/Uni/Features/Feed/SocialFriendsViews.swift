import SwiftUI

struct SocialPeerActions: View {
    let peer: SocialPeer
    let relationships: SocialRelationships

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
                action("Remove", .remove, id: "social-remove")
            case .blocked:
                EmptyView()
            }
        }
        .disabled(relationships.isWorking)
    }

    private func action(_ title: String, _ action: SocialRelationshipAction, id: String) -> some View {
        Button(title) { Task { await relationships.perform(action, on: peer) } }
            .buttonStyle(.bordered)
            .accessibilityIdentifier(id)
    }
}

struct SocialPeerRow: View {
    let peer: SocialPeer
    let relationships: SocialRelationships

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            NavigationLink {
                SocialCookProfileView(peer: peer, relationships: relationships)
            } label: {
                HStack(spacing: UniSpace.s3) {
                    SocialAvatar(name: peer.displayName, image: nil).frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: UniSpace.s1) {
                        Text(peer.displayName).uniText(UniFont.body)
                        Text("@\(peer.handle)").uniText(UniFont.bodySmall)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(peer.displayName)
            SocialPeerActions(peer: peer, relationships: relationships)
        }
        .padding(UniSpace.s3)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("social-peer-\(peer.handle)")
    }
}

struct SocialFriendsView: View {
    let relationships: SocialRelationships
    @State private var handle = ""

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
                    if let found = relationships.found {
                        SocialPeerRow(peer: found, relationships: relationships)
                    }
                    if let message = relationships.message {
                        Text(message).uniText(UniFont.bodySmall)
                            .accessibilityIdentifier("social-relationship-message")
                    }
                    section("Requests", relationships.incoming, count: relationships.incomingCount,
                            empty: "No pending requests.")
                    section("Friends", relationships.friends, count: relationships.friends.count,
                            empty: "No friends yet.")
                }
                .padding(UniSpace.s4)
            }
        }
        .task { await relationships.refresh() }
    }

    private func section(_ title: String, _ peers: [SocialPeer], count: Int, empty: String) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("\(title) \(count)").uniText(UniFont.section).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("social-section-\(title.lowercased())")
            if peers.isEmpty {
                Text(empty).uniText(UniFont.bodySmall)
            }
            ForEach(peers) { SocialPeerRow(peer: $0, relationships: relationships) }
        }
    }
}

struct SocialCookProfileView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case meals = "Meals", recipes = "Recipes"
        var id: String { rawValue }
    }

    let peer: SocialPeer
    let relationships: SocialRelationships
    @State private var segment = Segment.meals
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
                    HStack(spacing: UniSpace.s4) {
                        SocialAvatar(name: current.displayName, image: nil).frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: UniSpace.s1) {
                            Text(current.displayName).uniText(UniFont.section)
                                .accessibilityAddTraits(.isHeader)
                            Text("@\(current.handle)").uniText(UniFont.bodySmall)
                        }
                    }
                    if current.state == .blocked {
                        Text("This profile isn’t available.").uniText(UniFont.body)
                            .accessibilityIdentifier("social-cook-unavailable")
                    } else {
                        SocialPeerActions(peer: current, relationships: relationships)
                        Picker("Show", selection: $segment) {
                            ForEach(Segment.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("social-cook-segments")
                        switch segment {
                        case .meals:
                            NavigationLink {
                                SocialAccessBoundary { SocialMealFeedView(cook: current.cook) }
                            } label: {
                                SocialProfileRow(title: "Meals", icon: "photo.on.rectangle")
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("social-cook-meals")
                        case .recipes:
                            SocialCookRecipesList(cook: current.cook)
                        }
                    }
                }
                .padding(UniSpace.s4)
            }
        }
        .confirmationDialog("Remove \(current.displayName) from friends?", isPresented: $confirmsRemoval,
                            titleVisibility: .visible) {
            Button("Remove friend", role: .destructive) {
                Task { await relationships.perform(.remove, on: current) }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        if current.state == .friends {
            Menu {
                Button("Remove friend", role: .destructive) { confirmsRemoval = true }
                    .accessibilityIdentifier("social-menu-remove")
            } label: {
                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("More")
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

    init(account: UUID, services: SocialRelationshipServices) {
        _relationships = State(initialValue: SocialRelationships(account: account, services: services))
    }

    var body: some View { SocialFriendsEntry(relationships: relationships) }
}
