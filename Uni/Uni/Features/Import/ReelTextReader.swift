import CoreGraphics
import Vision

nonisolated protocol ReelTextReading: Sendable {
    func lines(in image: CGImage) -> [String]
}

nonisolated struct VisionReelTextReader: ReelTextReading {
    func lines(in image: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.5 else { return nil }
            return candidate.string
        }
    }
}
