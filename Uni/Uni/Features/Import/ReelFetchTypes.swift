import Foundation

nonisolated enum ReelFetchFailure: Error, Equatable {
    case invalidLink
    case hostNotAllowed
    case tooManyRedirects
    case pageUnavailable(status: Int)
    case pageTooLarge
    case noCaption
    case noVideo
    case videoUnavailable(status: Int)
    case videoTooLarge
    case videoTooLong
    case networkFailure
    case mediaUnreadable
    case noAudioTrack
}

nonisolated struct ReelFetchLimits: Sendable {
    var pageHostSuffixes: [String] = ["instagram.com"]
    var mediaHostSuffixes: [String] = ["cdninstagram.com", "fbcdn.net"]
    var maxPageBytes = 6_000_000
    var maxVideoBytes = 80_000_000
    var maxDurationSeconds = 180.0
    var maxRedirects = 3
    var sampleIntervalSeconds = 1.5
    var maxFrames = 60
    var frameMaxDimension = 768.0
    var requestTimeout: TimeInterval = 30
    var maxThumbnailBytes = 3_000_000

    func allowsPageHost(_ host: String) -> Bool {
        Self.host(host, matches: pageHostSuffixes)
    }

    func allowsMediaHost(_ host: String) -> Bool {
        Self.host(host, matches: mediaHostSuffixes)
    }

    private static func host(_ host: String, matches suffixes: [String]) -> Bool {
        let lowered = host.lowercased()
        return suffixes.contains { lowered == $0 || lowered.hasSuffix("." + $0) }
    }
}

nonisolated struct ReelFetchStats: Equatable, Sendable {
    var pageBytes = 0
    var videoBytes = 0
    var seconds = 0.0
}

nonisolated struct ReelMedia: Sendable {
    let audioURL: URL
    let frameURLs: [URL]
}

nonisolated struct ReelFetchResult: Sendable {
    let caption: String
    let media: Result<ReelMedia, ReelFetchFailure>
    let stats: ReelFetchStats
    var thumbnailURL: URL?
    var thumbnail: Data?
}

nonisolated protocol ReelMediaExtracting: Sendable {
    func extract(from video: URL, into directory: URL, limits: ReelFetchLimits) async throws -> ReelMedia
}
