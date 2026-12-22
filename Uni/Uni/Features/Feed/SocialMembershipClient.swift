import Foundation
import Supabase

extension SocialMembershipServices {
    static let live = Self(
        load: SocialMembershipClient.load,
        rules: { _ in nil },
        stageAvatar: SocialMembershipClient.stageAvatar,
        downloadAvatar: SocialMembershipClient.downloadAvatar,
        enroll: SocialMembershipClient.enroll,
        setDefaults: SocialMembershipClient.setDefaults
    )
}

enum SocialMembershipClient {
    static func load(account: UUID) async throws -> SocialMembershipState {
        let client = try await client(for: account)
        let decision: AccessDecision = try await client.rpc("social_access").execute().value
        try await checkSession(account)
        switch decision.status {
        case "needs_enrollment":
            guard let version = decision.rules_version, version > 0 else { return .unavailable }
            return .needsEnrollment(version: version, existing: decision.existing_identity)
        case "eligible":
            guard let version = decision.rules_version, version > 0 else { return .unavailable }
            let rows: [SocialMemberProfile] = try await client.from("my_social_profile").select().limit(1).execute().value
            try await checkSession(account)
            return rows.first.map(SocialMembershipState.eligible) ?? .unavailable
        default:
            return .unavailable
        }
    }

    static func stageAvatar(account: UUID, jpeg: Data) async throws -> String {
        let client = try await client(for: account)
        let path = "\(UUID().uuidString.lowercased()).jpg"
        _ = try await client.storage.from("social-avatars")
            .upload(path, data: jpeg, options: .init(contentType: "image/jpeg"))
        try await checkSession(account)
        return path
    }

    static func downloadAvatar(account: UUID, path: String) async throws -> Data {
        let client = try await client(for: account)
        let data = try await client.storage.from("social-avatars").download(path: path, cacheNonce: UUID().uuidString)
        try await checkSession(account)
        return data
    }

    static func enroll(account: UUID, identity: SocialIdentity, version: Int, avatarPath: String?) async throws -> UUID {
        let client = try await client(for: account)
        do {
            let id: UUID = try await client.rpc("enroll_social_member", params: Enrollment(
                requested_handle: identity.handle, requested_name: identity.displayName,
                rules_version: version, requested_avatar_path: avatarPath
            )).execute().value
            try await checkSession(account)
            return id
        } catch let error as PostgrestError where error.code == "23505" {
            throw SocialMembershipError.handleTaken
        } catch let error as PostgrestError where error.code == "22023" && error.message == "Accept the current social rules" {
            throw SocialMembershipError.rulesChanged
        }
    }

    static func setDefaults(account: UUID, defaults: SocialAudienceDefaults) async throws {
        let client = try await client(for: account)
        _ = try await client.rpc("set_social_audience_defaults", params: [
            "recipe_default": defaults.recipe.rawValue, "meal_default": defaults.meal.rawValue,
        ]).execute()
        try await checkSession(account)
    }

    private static func client(for account: UUID) async throws -> SupabaseClient {
        try Task.checkCancellation()
        let session = try await supabase.auth.session
        guard session.user.id == account, !session.isExpired else { throw SocialMembershipError.unavailable }
        let token = session.accessToken
        return SupabaseClient(
            supabaseURL: URL(string: Secrets.supabaseURL)!,
            supabaseKey: Secrets.supabasePublishableKey,
            options: .init(auth: .init(autoRefreshToken: false, accessToken: { token }))
        )
    }

    private static func checkSession(_ account: UUID) async throws {
        try Task.checkCancellation()
        let session = try await supabase.auth.session
        guard session.user.id == account, !session.isExpired else { throw SocialMembershipError.unavailable }
    }

    private nonisolated struct AccessDecision: Decodable, Sendable {
        let status: String
        let rules_version: Int?
        let existing_identity: SocialIdentity?
    }

    private nonisolated struct Enrollment: Encodable, Sendable {
        let requested_handle: String
        let requested_name: String
        let rules_version: Int
        let requested_avatar_path: String?
    }
}
