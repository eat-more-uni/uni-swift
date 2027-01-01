import Foundation
import Testing
@testable import Uni

@MainActor
@Suite(.serialized)
struct ShareImportClientTests {
    private let client: ShareImportClient
    private let reel = URL(string: "https://www.instagram.com/reel/SyntheticPost1/")!

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ShareImportStubProtocol.self]
        let session = URLSession(configuration: configuration)
        client = ShareImportClient(
            session: session,
            apiURL: URL(string: "https://api.invalid")!,
            supabaseURL: URL(string: "https://supabase.invalid")!,
            publishableKey: "synthetic-key",
            accessToken: { "synthetic-token" },
            reelFetcher: ReelFetcher(session: session)
        )
        ShareImportStubProtocol.reset()
    }

    private func importReel() async throws -> String? {
        try await client.importRecipe(from: reel, text: nil, imageURL: nil).title
    }

    @Test func caption_success_never_uses_reel_media() async throws {
        ShareImportStubProtocol.caption = .recipe(title: "Caption toast")
        #expect(try await importReel() == "Caption toast")
        #expect(ShareImportStubProtocol.paths == ["/v1/import"])
    }

    @Test(arguments: ["no_recipe_found", "post_unavailable", "extraction_failed", "social_unavailable"])
    func recoverable_caption_failure_uses_reel_media(code: String) async throws {
        ShareImportStubProtocol.caption = .failure(status: 422, code: code)
        #expect(try await importReel() == "Reel toast")
        #expect(ShareImportStubProtocol.paths == ["/v1/import", reel.path, "/v1/import/reel"])
    }

    @Test func caption_timeout_uses_reel_media() async throws {
        ShareImportStubProtocol.caption = .transport(.timedOut)
        #expect(try await importReel() == "Reel toast")
        #expect(ShareImportStubProtocol.paths == ["/v1/import", reel.path, "/v1/import/reel"])
    }

    @Test(arguments: [
        (422, "unsafe_source"),
        (503, "screening_unavailable"),
        (503, "quota_exhausted"),
        (429, "upstream_error"),
    ])
    func final_caption_failure_never_uses_reel_media(status: Int, code: String) async {
        ShareImportStubProtocol.caption = .failure(status: status, code: code)
        await #expect(throws: ShareImportError.server("Synthetic failure", code: code)) {
            _ = try await importReel()
        }
        #expect(ShareImportStubProtocol.paths == ["/v1/import"])
    }

    @Test func rate_limit_without_an_error_body_never_uses_reel_media() async {
        ShareImportStubProtocol.caption = .emptyFailure(status: 429)
        await #expect(throws: ShareImportError.self) {
            _ = try await importReel()
        }
        #expect(ShareImportStubProtocol.paths == ["/v1/import"])
    }
}

private final class ShareImportStubProtocol: URLProtocol, @unchecked Sendable {
    enum Reply {
        case recipe(title: String)
        case failure(status: Int, code: String)
        case emptyFailure(status: Int)
        case transport(URLError.Code)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var captionReply = Reply.transport(.badServerResponse)
    nonisolated(unsafe) private static var visited: [String] = []

    static var caption: Reply {
        get { lock.withLock { captionReply } }
        set { lock.withLock { captionReply = newValue } }
    }

    static var paths: [String] {
        lock.withLock { visited }
    }

    static func reset() {
        lock.withLock {
            captionReply = .transport(.badServerResponse)
            visited = []
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let path = request.url!.path
        Self.lock.withLock { Self.visited.append(path) }
        switch (request.url!.host, path) {
        case ("api.invalid", "/v1/import"):
            send(Self.caption)
        case ("api.invalid", "/v1/import/reel"):
            send(.recipe(title: "Reel toast"))
        case ("www.instagram.com", _):
            send(status: 200, body: #"<meta property="og:description" content="Synthetic caption">"#)
        default:
            send(.transport(.unsupportedURL))
        }
    }

    private func send(_ reply: Reply) {
        switch reply {
        case .recipe(let title):
            send(status: 200, body: #"""
            {"source_url":"https://www.instagram.com/reel/SyntheticPost1/","title":"\#(title)",
             "ingredients":[{"text":"Bread"}],"instructions":["Toast."],"warnings":[]}
            """#)
        case .failure(let status, let code):
            send(status: status, body: #"{"code":"\#(code)","message":"Synthetic failure"}"#)
        case .emptyFailure(let status):
            send(status: status, body: "")
        case .transport(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }

    private func send(status: Int, body: String) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
