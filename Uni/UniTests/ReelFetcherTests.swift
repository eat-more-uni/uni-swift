import Foundation
import Testing
@testable import Uni

private enum Reply {
    case page(String)
    case redirect(String)
    case body(status: Int, headers: [String: String], data: Data)
    case stalled
}

private final class ReelStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var routes: [String: (URLRequest) -> Reply] = [:]
    nonisolated(unsafe) static var stalledHosts: Set<String> = []
    nonisolated(unsafe) static var requests: [String: [URLRequest]] = [:]
    static let lock = NSLock()

    static func install(host: String, _ route: @escaping (URLRequest) -> Reply) {
        lock.lock(); defer { lock.unlock() }
        routes[host] = route
    }

    static func hasStalled(_ host: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return stalledHosts.contains(host)
    }

    static func requests(to host: String) -> [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return requests[host] ?? []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let route = Self.routes[host]
        Self.requests[host, default: []].append(request)
        Self.lock.unlock()
        guard let route else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        switch route(request) {
        case .page(let html):
            send(url: url, status: 200, headers: ["Content-Type": "text/html"], data: Data(html.utf8))
        case .redirect(let location):
            send(url: url, status: 302, headers: ["Location": location], data: Data())
        case .body(let status, let headers, let data):
            send(url: url, status: status, headers: headers, data: data)
        case .stalled:
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(count: 200_000))
            Self.lock.lock(); Self.stalledHosts.insert(host); Self.lock.unlock()
        }
    }

    private func send(url: URL, status: Int, headers: [String: String], data: Data) {
        var fields = headers
        if fields["Content-Length"] == nil { fields["Content-Length"] = String(data.count) }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: fields)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

private struct StubExtractor: ReelMediaExtracting {
    var outcome: Result<Void, ReelFetchFailure> = .success(())
    var observeVideo: (@Sendable (URL, Int) -> Void)?

    func extract(from video: URL, into directory: URL, limits: ReelFetchLimits) async throws -> ReelMedia {
        let size = (try? Data(contentsOf: video).count) ?? -1
        observeVideo?(video, size)
        try outcome.get()
        let audio = directory.appendingPathComponent("audio.m4a")
        let frame = directory.appendingPathComponent("frame-0.jpg")
        try Data([1]).write(to: audio)
        try Data([2]).write(to: frame)
        return ReelMedia(audioURL: audio, frameURLs: [frame])
    }
}

private struct Harness {
    let id = "r" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    let workRoot = FileManager.default.temporaryDirectory.appendingPathComponent("reel-tests-\(UUID().uuidString)")

    var pageHost: String { "www.\(id).test" }
    var mediaHost: String { "video.\(id).test" }
    var link: URL { URL(string: "https://\(pageHost)/reel/SyntheticPost1/")! }
    var videoURL: String { "https://\(mediaHost)/clip.mp4" }

    var limits: ReelFetchLimits {
        var limits = ReelFetchLimits()
        limits.pageHostSuffixes = ["\(id).test"]
        limits.mediaHostSuffixes = ["video.\(id).test"]
        limits.maxPageBytes = 20_000
        limits.maxVideoBytes = 10_000
        limits.maxRedirects = 2
        return limits
    }

    func fetcher(extractor: any ReelMediaExtracting = StubExtractor()) -> ReelFetcher {
        try? FileManager.default.createDirectory(at: workRoot, withIntermediateDirectories: true)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReelStubProtocol.self]
        return ReelFetcher(
            session: URLSession(configuration: configuration),
            limits: limits,
            extractor: extractor,
            workRoot: workRoot
        )
    }

    func page(caption: String = "Synthetic: salt, then pasta.", video: Bool = true) -> String {
        let escapedVideo = videoURL.replacingOccurrences(of: "/", with: "\\/")
        let versions = video ? #"{"video_versions":[{"type":101,"url":"\#(escapedVideo)"}]}"# : "{}"
        return #"<html><head><meta property="og:description" content="\#(caption)" /></head><body><script>\#(versions)</script></body></html>"#
    }

    func installPage(_ html: String, video: Reply = .body(status: 200, headers: [:], data: Data(count: 4_000))) {
        ReelStubProtocol.install(host: pageHost) { _ in .page(html) }
        ReelStubProtocol.install(host: mediaHost) { _ in video }
    }

    func leftovers() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: workRoot.path)) ?? []
    }
}

struct ReelPageTests {
    @Test func extractsCaptionFromDescriptionPrefix() {
        let html = #"<meta property="og:description" content="12 likes, 3 comments - cook on May 1, 2026: &quot;Boil &amp; salt &#39;it&#39; &#x2764;&quot;." />"#
        #expect(ReelPage(html: html).caption == "Boil & salt 'it' \u{2764}")
    }

    @Test func keepsDescriptionWithoutPrefix() {
        let html = #"<meta content="Just words" property="og:description">"#
        #expect(ReelPage(html: html).caption == "Just words")
    }

    @Test func decodesEscapedVideoURL() {
        let html = #"x"video_versions":[{"width":1,"url":"https:\/\/cdn.example.test\/a.mp4?x=1\u0026y=2"}]"#
        #expect(ReelPage(html: html).videoURL?.absoluteString == "https://cdn.example.test/a.mp4?x=1&y=2")
    }

    @Test func reportsMissingParts() {
        let page = ReelPage(html: "<html></html>")
        #expect(page.caption == nil)
        #expect(page.videoURL == nil)
    }
}

struct ReelFetcherTests {
    @Test func returnsCaptionMediaAndCleansUp() async throws {
        let harness = Harness()
        harness.installPage(harness.page())
        let seen = LockedBox<Int>(-1)
        let fetcher = harness.fetcher(extractor: StubExtractor(observeVideo: { _, size in seen.value = size }))

        let observed = try await fetcher.fetch(link: harness.link) { result -> (String, Bool, Int, Int) in
            let media = try result.media.get()
            let present = FileManager.default.fileExists(atPath: media.audioURL.path)
            return (result.caption, present, media.frameURLs.count, result.stats.videoBytes)
        }

        #expect(observed == ("Synthetic: salt, then pasta.", true, 1, 4_000))
        #expect(seen.value == 4_000)
        #expect(harness.leftovers().isEmpty)
    }

    @Test func removesVideoBeforeHandingOverMedia() async throws {
        let harness = Harness()
        harness.installPage(harness.page())
        let names = try await harness.fetcher().fetch(link: harness.link) { result in
            let media = try result.media.get()
            return try FileManager.default.contentsOfDirectory(atPath: media.audioURL.deletingLastPathComponent().path)
        }
        #expect(!names.contains("video.mp4"))
        #expect(harness.leftovers().isEmpty)
    }

    @Test func sendsDesktopAgentWithoutCookies() async throws {
        let harness = Harness()
        harness.installPage(harness.page())
        _ = try await harness.fetcher().fetch(link: harness.link) { _ in }
        let request = try #require(ReelStubProtocol.requests(to: harness.pageHost).first)
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.contains("Macintosh") == true)
        #expect(request.value(forHTTPHeaderField: "Sec-Fetch-Mode") == "navigate")
        #expect(request.value(forHTTPHeaderField: "Accept")?.hasPrefix("text/html") == true)
        #expect(request.httpShouldHandleCookies == false)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    }

    @Test func fallsBackToCaptionWhenNoVideo() async throws {
        let harness = Harness()
        harness.installPage(harness.page(video: false))
        let result = try await harness.fetcher().fetch(link: harness.link) { ($0.caption, $0.media) }
        #expect(result.0 == "Synthetic: salt, then pasta.")
        #expect(result.1.failure == .noVideo)
        #expect(harness.leftovers().isEmpty)
    }

    @Test func rejectsOversizedVideoWithoutKeepingIt() async throws {
        let harness = Harness()
        harness.installPage(harness.page(), video: .body(status: 200, headers: [:], data: Data(count: 20_000)))
        let media = try await harness.fetcher().fetch(link: harness.link) { $0.media }
        #expect(media.failure == .videoTooLarge)
        #expect(harness.leftovers().isEmpty)
    }

    @Test func rejectsOversizedPage() async throws {
        let harness = Harness()
        harness.installPage(String(repeating: "a", count: 30_000))
        await expectFailure(.pageTooLarge) { try await harness.fetcher().fetch(link: harness.link) { _ in } }
        #expect(harness.leftovers().isEmpty)
    }

    @Test func reportsPageStatus() async {
        let harness = Harness()
        ReelStubProtocol.install(host: harness.pageHost) { _ in .body(status: 404, headers: [:], data: Data()) }
        await expectFailure(.pageUnavailable(status: 404)) { try await harness.fetcher().fetch(link: harness.link) { _ in } }
    }

    @Test func reportsMissingCaption() async {
        let harness = Harness()
        harness.installPage("<html></html>")
        await expectFailure(.noCaption) { try await harness.fetcher().fetch(link: harness.link) { _ in } }
    }

    @Test func rejectsLinksOutsideAllowedHosts() async {
        let harness = Harness()
        let fetcher = harness.fetcher()
        await expectFailure(.hostNotAllowed) { try await fetcher.fetch(link: URL(string: "https://evil.example.com/reel/abc/")!) { _ in } }
        await expectFailure(.invalidLink) { try await fetcher.fetch(link: URL(string: "http://\(harness.pageHost)/reel/abc/")!) { _ in } }
        await expectFailure(.invalidLink) { try await fetcher.fetch(link: URL(string: "https://\(harness.pageHost)/explore/")!) { _ in } }
    }

    @Test func rejectsRedirectToForeignHost() async {
        let harness = Harness()
        ReelStubProtocol.install(host: harness.pageHost) { _ in .redirect("https://evil.example.com/reel/abc/") }
        await expectFailure(.hostNotAllowed) { try await harness.fetcher().fetch(link: harness.link) { _ in } }
    }

    @Test func rejectsRedirectLoops() async {
        let harness = Harness()
        ReelStubProtocol.install(host: harness.pageHost) { _ in .redirect("/reel/Again/") }
        await expectFailure(.tooManyRedirects) { try await harness.fetcher().fetch(link: harness.link) { _ in } }
    }

    @Test func rejectsVideoOnForeignHost() async throws {
        let harness = Harness()
        let html = harness.page().replacingOccurrences(of: harness.mediaHost, with: "evil.example.com")
        harness.installPage(html)
        let media = try await harness.fetcher().fetch(link: harness.link) { $0.media }
        #expect(media.failure == .hostNotAllowed)
    }

    @Test func downloadsThumbnailFromAllowedMediaHost() async throws {
        let harness = Harness()
        let thumbnailURL = "https://\(harness.mediaHost)/cover.jpg"
        let html = harness.page().replacingOccurrences(
            of: "</head>", with: #"<meta property="og:image" content="\#(thumbnailURL)" /></head>"#
        )
        harness.installPage(html)
        let cover = Data(repeating: 7, count: 500)
        ReelStubProtocol.install(host: harness.mediaHost) { request in
            request.url?.path == "/cover.jpg"
                ? .body(status: 200, headers: [:], data: cover)
                : .body(status: 200, headers: [:], data: Data(count: 4_000))
        }
        let thumbnail = try await harness.fetcher().fetch(link: harness.link) { $0.thumbnail }
        #expect(thumbnail == cover)
    }

    @Test func skipsThumbnailOnForeignHostWithoutFailingTheFetch() async throws {
        let harness = Harness()
        let html = harness.page().replacingOccurrences(
            of: "</head>", with: #"<meta property="og:image" content="https://evil.example.com/cover.jpg" /></head>"#
        )
        harness.installPage(html)
        let observed = try await harness.fetcher().fetch(link: harness.link) { ($0.thumbnail, $0.caption) }
        #expect(observed.0 == nil)
        #expect(observed.1 == "Synthetic: salt, then pasta.")
        #expect(ReelStubProtocol.requests(to: "evil.example.com").isEmpty)
    }

    @Test func surfacesExtractorFailureAndCleansUp() async throws {
        let harness = Harness()
        harness.installPage(harness.page())
        let fetcher = harness.fetcher(extractor: StubExtractor(outcome: .failure(.noAudioTrack)))
        let media = try await fetcher.fetch(link: harness.link) { $0.media }
        #expect(media.failure == .noAudioTrack)
        #expect(harness.leftovers().isEmpty)
    }

    @Test func cleansUpWhenCallerThrows() async {
        struct Boom: Error {}
        let harness = Harness()
        harness.installPage(harness.page())
        await #expect(throws: Boom.self) {
            try await harness.fetcher().fetch(link: harness.link) { _ in throw Boom() }
        }
        #expect(harness.leftovers().isEmpty)
    }

    @Test func cleansUpWhenCancelledMidDownload() async throws {
        let harness = Harness()
        harness.installPage(harness.page(), video: .stalled)
        var limits = harness.limits
        limits.maxVideoBytes = 50_000_000
        let fetcher = ReelFetcher(
            session: harness.fetcher().session,
            limits: limits,
            extractor: StubExtractor(),
            workRoot: harness.workRoot
        )
        let task = Task { try await fetcher.fetch(link: harness.link) { _ in } }
        for _ in 0..<500 where !ReelStubProtocol.hasStalled(harness.mediaHost) {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(ReelStubProtocol.hasStalled(harness.mediaHost))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(harness.leftovers().isEmpty)
    }
}

struct AVReelMediaExtractorTests {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("av-reel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func extractsAudioAndSampledFrames() async throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let video = directory.appendingPathComponent("video.mp4")
        try await SyntheticClip.write(seconds: 3, withAudio: true, to: video)
        var limits = ReelFetchLimits()
        limits.sampleIntervalSeconds = 0.5
        limits.maxFrames = 4

        let media = try await AVReelMediaExtractor().extract(from: video, into: directory, limits: limits)

        #expect(FileManager.default.fileExists(atPath: media.audioURL.path))
        #expect(media.audioURL.pathExtension == "m4a")
        #expect(media.frameURLs.count == 4)
        #expect(Set(try media.frameURLs.map { try Data(contentsOf: $0) }).count == 4)
        #expect(media.frameURLs.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func rejectsClipsLongerThanTheLimit() async throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let video = directory.appendingPathComponent("video.mp4")
        try await SyntheticClip.write(seconds: 3, withAudio: true, to: video)
        var limits = ReelFetchLimits()
        limits.maxDurationSeconds = 1
        await expectFailure(.videoTooLong) { try await AVReelMediaExtractor().extract(from: video, into: directory, limits: limits) }
    }

    @Test func reportsClipsWithoutAudio() async throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let video = directory.appendingPathComponent("video.mp4")
        try await SyntheticClip.write(seconds: 2, withAudio: false, to: video)
        await expectFailure(.noAudioTrack) { try await AVReelMediaExtractor().extract(from: video, into: directory, limits: ReelFetchLimits()) }
    }

    @Test func reportsUnreadableFiles() async throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let video = directory.appendingPathComponent("video.mp4")
        try Data(count: 2_000).write(to: video)
        await expectFailure(.mediaUnreadable) { try await AVReelMediaExtractor().extract(from: video, into: directory, limits: ReelFetchLimits()) }
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }
}

private extension Result where Failure == ReelFetchFailure {
    var failure: ReelFetchFailure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}

private func expectFailure<Value>(
    _ expected: ReelFetchFailure,
    _ operation: () async throws -> Value,
    sourceLocation: SourceLocation = #_sourceLocation
) async {
    do {
        _ = try await operation()
        Issue.record("Expected \(expected)", sourceLocation: sourceLocation)
    } catch let failure as ReelFetchFailure {
        #expect(failure == expected, sourceLocation: sourceLocation)
    } catch {
        Issue.record("Unexpected error \(error)", sourceLocation: sourceLocation)
    }
}
