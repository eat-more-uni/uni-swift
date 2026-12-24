import Foundation
import Supabase

extension SocialRelationshipServices {
    static let live = Self(
        lookup: SocialRelationshipClient.lookup,
        change: SocialRelationshipClient.change,
        list: SocialRelationshipClient.list
    )
}

enum SocialRelationshipClient {
    static func lookup(account: UUID, handle: String) async throws -> SocialPeer? {
        try await call(account) { client in
            try await client.rpc("lookup_social_handle", params: ["handle_query": handle]).execute().value
        }
    }

    static func change(
        account: UUID, target: UUID, action: SocialRelationshipAction, token: UUID?
    ) async throws -> SocialRelationship {
        try await call(account) { client in
            try await client.rpc("change_social_relationship", params: Change(
                target_profile_id: target, action: action.rawValue, expected_request_id: token
            )).execute().value
        }
    }

    static func list(account: UUID, kind: SocialConnectionKind, offset: Int) async throws -> SocialConnectionPage {
        try await call(account) { client in
            try await client.rpc("list_social_connections", params: Listing(
                kind: kind.rawValue, page_offset: offset
            )).execute().value
        }
    }

    private static func call<T: Sendable>(
        _ account: UUID, _ body: (SupabaseClient) async throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        let session = try await supabase.auth.session
        guard session.user.id == account, !session.isExpired else { throw SocialRelationshipError.unavailable }
        let token = session.accessToken
        let client = SupabaseClient(
            supabaseURL: URL(string: Secrets.supabaseURL)!,
            supabaseKey: Secrets.supabasePublishableKey,
            options: .init(auth: .init(autoRefreshToken: false, accessToken: { token }))
        )
        do {
            let value = try await body(client)
            try Task.checkCancellation()
            let current = try await supabase.auth.session
            guard current.user.id == account else { throw SocialRelationshipError.unavailable }
            return value
        } catch let error as PostgrestError {
            switch error.code {
            case "22023": throw SocialRelationshipError.stale
            case "P0002": throw SocialRelationshipError.unavailable
            case "PT429": throw SocialRelationshipError.rateLimited
            default: throw error
            }
        }
    }

    private nonisolated struct Change: Encodable, Sendable {
        let target_profile_id: UUID
        let action: String
        let expected_request_id: UUID?
    }

    private nonisolated struct Listing: Encodable, Sendable {
        let kind: String
        let page_offset: Int
    }
}
