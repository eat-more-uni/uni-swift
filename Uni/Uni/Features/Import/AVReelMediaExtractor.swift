import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct AVReelMediaExtractor: ReelMediaExtracting {
    var textReader: any ReelTextReading = VisionReelTextReader()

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
        let sampled = try await frames(of: asset, duration: duration, into: directory, limits: limits)
        try await exportAudio(of: asset, to: audioURL)
        let selector = ReelFrameSelector(maxTextFrames: limits.maxTextFrames, spreadFrameCount: limits.spreadFrameCount)
        let selected = selector.select(from: sampled.map(\.lines))
        let discarded = Set(sampled.indices).subtracting(selected)
        for index in discarded {
            try FileManager.default.removeItem(at: sampled[index].url)
        }
        return ReelMedia(
            audioURL: audioURL,
            frameURLs: selected.map { sampled[$0].url },
            frameTexts: selected.map { sampled[$0].lines.joined(separator: "\n") }
        )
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
    ) async throws -> [(url: URL, lines: [String])] {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: limits.frameMaxDimension, height: limits.frameMaxDimension)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        let perInterval = Int((duration / limits.sampleIntervalSeconds).rounded(.up))
        let count = max(1, min(limits.maxSampledFrames, max(perInterval, limits.spreadFrameCount)))
        let times = (0..<count).map { index in
            CMTime(seconds: duration * (Double(index) + 0.5) / Double(count), preferredTimescale: 600)
        }

        var sampled: [(url: URL, lines: [String])] = []
        do {
            for await result in generator.images(for: times) {
                try Task.checkCancellation()
                guard case .success(_, let image, _) = result else { continue }
                let url = directory.appendingPathComponent("frame-\(sampled.count).jpg")
                try writeJPEG(image, to: url)
                sampled.append((url, textReader.lines(in: image)))
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReelFetchFailure.mediaUnreadable
        }
        guard !sampled.isEmpty else { throw ReelFetchFailure.mediaUnreadable }
        return sampled
    }

    private func writeJPEG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ReelFetchFailure.mediaUnreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ReelFetchFailure.mediaUnreadable }
    }
}
