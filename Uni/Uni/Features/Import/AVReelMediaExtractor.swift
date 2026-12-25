import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct AVReelMediaExtractor: ReelMediaExtracting {
    func extract(from video: URL, into directory: URL, limits: ReelFetchLimits) async throws -> ReelMedia {
        let asset = AVURLAsset(url: video)
        let duration: Double
        do {
            duration = try await asset.load(.duration).seconds
        } catch {
            throw ReelFetchFailure.mediaUnreadable
        }
        guard duration.isFinite, duration > 0 else { throw ReelFetchFailure.mediaUnreadable }
        guard duration <= limits.maxDurationSeconds else { throw ReelFetchFailure.videoTooLong }

        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        guard !audioTracks.isEmpty else { throw ReelFetchFailure.noAudioTrack }

        let audioURL = directory.appendingPathComponent("audio.m4a")
        let frameURLs = try await frames(of: asset, duration: duration, into: directory, limits: limits)
        try await exportAudio(of: asset, to: audioURL)
        return ReelMedia(audioURL: audioURL, frameURLs: frameURLs)
    }

    private func exportAudio(of asset: AVURLAsset, to url: URL) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw ReelFetchFailure.mediaUnreadable
        }
        do {
            try await session.export(to: url, as: .m4a)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReelFetchFailure.mediaUnreadable
        }
    }

    private func frames(
        of asset: AVURLAsset,
        duration: Double,
        into directory: URL,
        limits: ReelFetchLimits
    ) async throws -> [URL] {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: limits.frameMaxDimension, height: limits.frameMaxDimension)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        let count = max(1, min(limits.maxFrames, Int((duration / limits.sampleIntervalSeconds).rounded(.up))))
        let times = (0..<count).map { index in
            CMTime(seconds: duration * (Double(index) + 0.5) / Double(count), preferredTimescale: 600)
        }

        var urls: [URL] = []
        do {
            for await result in generator.images(for: times) {
                try Task.checkCancellation()
                guard case .success(_, let image, _) = result else { continue }
                let url = directory.appendingPathComponent("frame-\(urls.count).jpg")
                try writeJPEG(image, to: url)
                urls.append(url)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReelFetchFailure.mediaUnreadable
        }
        guard !urls.isEmpty else { throw ReelFetchFailure.mediaUnreadable }
        return urls
    }

    private func writeJPEG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ReelFetchFailure.mediaUnreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ReelFetchFailure.mediaUnreadable }
    }
}
