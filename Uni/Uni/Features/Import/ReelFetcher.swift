import Foundation

nonisolated struct ReelFetcher: Sendable {
    static let desktopUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    static let navigationHeaders = [
        "User-Agent": desktopUserAgent,
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "Accept-Language": "en-US,en;q=0.9",
        "Sec-Fetch-Dest": "document",
        "Sec-Fetch-Mode": "navigate",
        "Sec-Fetch-Site": "none",
    ]

    let session: URLSession
    let limits: ReelFetchLimits
    let extractor: any ReelMediaExtracting
    let workRoot: URL

    init(
        session: URLSession = ReelFetcher.makeSession(),
        limits: ReelFetchLimits = ReelFetchLimits(),
        extractor: any ReelMediaExtracting = AVReelMediaExtractor(),
        workRoot: URL = FileManager.default.temporaryDirectory
    ) {
        self.session = session
        self.limits = limits
        self.extractor = extractor
        self.workRoot = workRoot
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }

    func fetch<Value>(
        link: URL,
        use body: (ReelFetchResult) async throws -> Value
    ) async throws -> Value {
        let directory = workRoot.appendingPathComponent("reel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let result = try await load(link: link, directory: directory)
        return try await body(result)
    }

    private func load(link: URL, directory: URL) async throws -> ReelFetchResult {
        try validate(link: link)
        let started = ContinuousClock.now
        var stats = ReelFetchStats()

        let pageBytes = try await download(
            from: link,
            to: nil,
            maxBytes: limits.maxPageBytes,
            allowsHost: limits.allowsPageHost,
            tooLarge: .pageTooLarge,
            unavailable: { .pageUnavailable(status: $0) }
        )
        stats.pageBytes = pageBytes.count
        let page = ReelPage(html: String(decoding: pageBytes.data, as: UTF8.self))
        guard let caption = page.caption else { throw ReelFetchFailure.noCaption }

        var thumbnail: Data?
        if let thumbnailURL = page.thumbnailURL {
            thumbnail = try? await download(
                from: thumbnailURL,
                to: nil,
                maxBytes: limits.maxThumbnailBytes,
                allowsHost: limits.allowsMediaHost,
                tooLarge: .pageTooLarge,
                unavailable: { .pageUnavailable(status: $0) }
            ).data
            try Task.checkCancellation()
        }

        let media: Result<ReelMedia, ReelFetchFailure>
        do {
            guard let videoURL = page.videoURL else { throw ReelFetchFailure.noVideo }
            let videoFile = directory.appendingPathComponent("video.mp4")
            let videoBytes = try await download(
                from: videoURL,
                to: videoFile,
                maxBytes: limits.maxVideoBytes,
                allowsHost: limits.allowsMediaHost,
                tooLarge: .videoTooLarge,
                unavailable: { .videoUnavailable(status: $0) }
            )
            stats.videoBytes = videoBytes.count
            let extracted = try await extractor.extract(from: videoFile, into: directory, limits: limits)
            try? FileManager.default.removeItem(at: videoFile)
            media = .success(extracted)
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as ReelFetchFailure {
            media = .failure(failure)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            media = .failure(.mediaUnreadable)
        }

        let elapsed = started.duration(to: .now)
        stats.seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        return ReelFetchResult(
            caption: caption, media: media, stats: stats,
            thumbnailURL: page.thumbnailURL, thumbnail: thumbnail
        )
    }

    private func validate(link: URL) throws {
        guard link.scheme?.lowercased() == "https", let host = link.host else {
            throw ReelFetchFailure.invalidLink
        }
        guard limits.allowsPageHost(host) else { throw ReelFetchFailure.hostNotAllowed }
        let parts = link.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2, ["reel", "reels", "p"].contains(parts[0]) else {
            throw ReelFetchFailure.invalidLink
        }
    }

    private func download(
        from start: URL,
        to file: URL?,
        maxBytes: Int,
        allowsHost: (String) -> Bool,
        tooLarge: ReelFetchFailure,
        unavailable: (Int) -> ReelFetchFailure
    ) async throws -> DownloadedBytes {
        var url = start
        for hop in 0...limits.maxRedirects {
            guard url.scheme?.lowercased() == "https", let host = url.host, allowsHost(host) else {
                throw ReelFetchFailure.hostNotAllowed
            }
            var request = URLRequest(url: url, timeoutInterval: limits.requestTimeout)
            request.httpShouldHandleCookies = false
            for (field, value) in Self.navigationHeaders {
                request.setValue(value, forHTTPHeaderField: field)
            }

            let bytes: URLSession.AsyncBytes
            let response: URLResponse
            do {
                (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch {
                throw ReelFetchFailure.networkFailure
            }
            guard let http = response as? HTTPURLResponse else { throw ReelFetchFailure.networkFailure }

            if (300..<400).contains(http.statusCode) {
                guard hop < limits.maxRedirects else { throw ReelFetchFailure.tooManyRedirects }
                guard let location = http.value(forHTTPHeaderField: "Location"),
                      let next = URL(string: location, relativeTo: url)?.absoluteURL else {
                    throw unavailable(http.statusCode)
                }
                url = next
                continue
            }
            guard http.statusCode == 200 else { throw unavailable(http.statusCode) }
            if http.expectedContentLength > Int64(maxBytes) { throw tooLarge }

            return try await collect(bytes, to: file, maxBytes: maxBytes, tooLarge: tooLarge)
        }
        throw ReelFetchFailure.tooManyRedirects
    }

    private func collect(
        _ bytes: URLSession.AsyncBytes,
        to file: URL?,
        maxBytes: Int,
        tooLarge: ReelFetchFailure
    ) async throws -> DownloadedBytes {
        var handle: FileHandle?
        if let file {
            FileManager.default.createFile(atPath: file.path, contents: nil)
            handle = try FileHandle(forWritingTo: file)
        }
        defer { try? handle?.close() }

        var total = 0
        var chunk = Data()
        chunk.reserveCapacity(65_536)
        var kept = Data()

        func flush() throws {
            guard !chunk.isEmpty else { return }
            if let handle { try handle.write(contentsOf: chunk) } else { kept.append(chunk) }
            chunk.removeAll(keepingCapacity: true)
        }

        do {
            for try await byte in bytes {
                total += 1
                if total > maxBytes { throw tooLarge }
                chunk.append(byte)
                if chunk.count >= 65_536 {
                    try Task.checkCancellation()
                    try flush()
                }
            }
            try Task.checkCancellation()
            try flush()
        } catch let failure as ReelFetchFailure {
            throw failure
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ReelFetchFailure.networkFailure
        }
        return DownloadedBytes(count: total, data: kept)
    }
}

nonisolated private struct DownloadedBytes {
    let count: Int
    let data: Data
}

nonisolated private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
