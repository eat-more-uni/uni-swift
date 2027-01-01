import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct ShareCoverOutcome: Equatable, Sendable {
    let data: Data?
    let warning: String?

    static let notRequested = ShareCoverOutcome(data: nil, warning: nil)
    static let missing = ShareCoverOutcome(data: nil, warning: "Saved without a cover image. None could be loaded.")
}

nonisolated enum ShareCover {
    static func resolve(
        thumbnail: Data?,
        frame: Data?,
        remote: (() async throws -> Data?)?,
        prepare: (Data) throws -> Data
    ) async -> ShareCoverOutcome {
        if let thumbnail, let prepared = try? prepare(thumbnail) {
            return ShareCoverOutcome(data: prepared, warning: nil)
        }
        if let remote, let fetched = try? await remote() {
            return ShareCoverOutcome(data: fetched, warning: nil)
        }
        if let frame, let prepared = try? prepare(frame) {
            return ShareCoverOutcome(data: prepared, warning: nil)
        }
        return .missing
    }

    static func contentType(of data: Data) -> UTType {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source) as String?,
              let type = UTType(identifier) else { return .jpeg }
        return type
    }
}

@MainActor
final class ShareCoverLoader {
    private var task: Task<ShareCoverOutcome, Never>?

    func start(_ work: @escaping () async -> ShareCoverOutcome) {
        task = Task { await work() }
    }

    func outcome() async -> ShareCoverOutcome {
        guard let task else { return .notRequested }
        return await task.value
    }
}

nonisolated struct ReelLocalCover: Sendable, Equatable {
    var thumbnail: Data?
    var frame: Data?

    static let none = ReelLocalCover()

    static func isReelLink(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              host == "instagram.com" || host.hasSuffix(".instagram.com") else { return false }
        return url.pathComponents.contains("reel")
    }

    static func fetch(link: URL) async -> ReelLocalCover {
        let fetched = try? await ReelFetcher().fetch(link: link) { result -> ReelLocalCover in
            var frame: Data?
            if let media = try? result.media.get(), let first = media.frameURLs.first {
                frame = try? Data(contentsOf: first)
            }
            return ReelLocalCover(thumbnail: result.thumbnail, frame: frame)
        }
        return fetched ?? .none
    }
}
