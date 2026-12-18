import AVFoundation
import Foundation
import Speech

@available(iOS 26.0, *)
nonisolated enum PrototypeSpeechReader {
    enum Failure: LocalizedError {
        case unavailable, languageDownload, duration, fileSize, noAudio, unsupportedVideo, noSpeech

        var errorDescription: String? {
            switch self {
            case .unavailable: "On-device transcription isn’t available for your device or language. You can paste a transcript instead."
            case .languageDownload: "Couldn’t download Apple’s speech files. Check your connection and try again, or paste a transcript."
            case .duration: "Choose a recording or clip no longer than two minutes."
            case .fileSize: "Choose a readable file smaller than 100 MB."
            case .noAudio: "This file has no readable audio track. Try a clip with spoken instructions."
            case .unsupportedVideo: "Couldn’t read this video’s audio track. Try another file."
            case .noSpeech: "No clear speech found. Try a quieter recording, or paste a transcript."
            }
        }
    }

    @concurrent static func read(_ url: URL) async throws -> InternalPrototypeDraft {
        try Task.checkCancellation()
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let fileSize = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (1..<100_000_000).contains(fileSize) else { throw Failure.fileSize }
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        guard seconds.isFinite && seconds > 0 && seconds <= 120 else { throw Failure.duration }
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw Failure.noAudio }
        let isVideo = try await !asset.loadTracks(withMediaType: .video).isEmpty
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current)
        else { throw Failure.unavailable }

        let transcriber = SpeechTranscriber(locale: locale, preset: .offlineTranscription)
        do {
            if let installation = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try Task.checkCancellation()
                try await installation.downloadAndInstall()
            }
        } catch {
            try Task.checkCancellation()
            throw Failure.languageDownload
        }
        try Task.checkCancellation()
        // Only video needs conversion. The working audio copy is private to this request.
        let audioURL: URL
        if isVideo {
            audioURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
        } else {
            audioURL = url
        }
        defer { if isVideo { try? FileManager.default.removeItem(at: audioURL) } }
        if isVideo {
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A),
                  export.supportedFileTypes.contains(.m4a) else { throw Failure.unsupportedVideo }
            try await export.export(to: audioURL, as: .m4a)
        }
        try Task.checkCancellation()
        let audio = try AVAudioFile(forReading: audioURL)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let transcript: String = collect(transcriber)
        do {
            let lastSample = try await analyzer.analyzeSequence(from: audio)
            try Task.checkCancellation()
            guard let lastSample else { throw Failure.noSpeech }
            try await analyzer.finalizeAndFinish(through: lastSample)
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
        let words = try await transcript
        try Task.checkCancellation()
        guard let draft = InternalPrototypeDraft.fromMediaText(words, kind: isVideo ? .video : .audio) else {
            throw Failure.noSpeech
        }
        return draft
    }

    @concurrent private static func collect(_ transcriber: SpeechTranscriber) async throws -> String {
        var segments: [String] = []
        for try await result in transcriber.results where result.isFinal {
            let segment = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            if !segment.isEmpty { segments.append(segment) }
        }
        return segments.joined(separator: " ")
    }
}
