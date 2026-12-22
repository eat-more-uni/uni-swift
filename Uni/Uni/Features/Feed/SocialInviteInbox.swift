import Foundation
import Observation

@Observable
final class SocialInviteInbox {
    private(set) var pendingURL: URL?

    func receive(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "uni", parts.host == "invite", parts.user == nil,
              parts.password == nil, parts.port == nil, parts.query == nil, parts.fragment == nil,
              parts.percentEncodedPath.first == "/" else { return }
        let token = parts.percentEncodedPath.dropFirst()
        guard (1...512).contains(token.utf8.count), token.utf8.allSatisfy({ byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte)
                || byte == 45 || byte == 95
        }) else { return }
        pendingURL = url
    }

    func clear(_ url: URL) {
        if pendingURL == url { pendingURL = nil }
    }
}
