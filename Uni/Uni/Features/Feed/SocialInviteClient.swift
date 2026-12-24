import Foundation
import Supabase

extension SocialInviteServices {
    static let live = Self(
        create: SocialInviteClient.create,
        preview: SocialInviteClient.preview,
        redeem: SocialInviteClient.redeem
    )
}

enum SocialInviteClient {
    static func create(account: UUID) async throws -> SocialInviteLink {
        try await call(account) { client in
            try await client.rpc("create_social_invite").execute().value
        }
    }

    static func preview(account: UUID, token: String) async throws -> SocialInviter? {
        try await call(account) { client in
            try await client.rpc("preview_social_invite", params: Token(invite_token: token)).execute().value
        }
    }

    static func redeem(account: UUID, token: String) async throws -> SocialInviteOutcome {
        try await call(account) { client in
            try await client.rpc("redeem_social_invite", params: Token(invite_token: token)).execute().value
        }
    }

    private static func call<T: Sendable>(
        _ account: UUID, _ body: (SupabaseClient) async throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        let session = try await supabase.auth.session
        guard session.user.id == account, !session.isExpired else { throw SocialRelationshipError.unavailable }
        let accessToken = session.accessToken
        let client = SupabaseClient(
            supabaseURL: URL(string: Secrets.supabaseURL)!,
            supabaseKey: Secrets.supabasePublishableKey,
            options: .init(auth: .init(autoRefreshToken: false, accessToken: { accessToken }))
        )
        do {
            let value = try await body(client)
            try Task.checkCancellation()
            guard try await supabase.auth.session.user.id == account else { throw SocialRelationshipError.unavailable }
            return value
        } catch let error as PostgrestError {
            switch error.code {
            case "P0002": throw SocialRelationshipError.unavailable
            case "PT429": throw SocialRelationshipError.rateLimited
            default: throw error
            }
        }
    }

    private nonisolated struct Token: Encodable, Sendable {
        let invite_token: String
    }
}
