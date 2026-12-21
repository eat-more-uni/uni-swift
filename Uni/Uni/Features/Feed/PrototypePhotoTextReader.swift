import Foundation
import UniformTypeIdentifiers
import Vision

/// Local-only adapter. The picker owns access to the original; only recognized text returns to the editor.
nonisolated enum PrototypePhotoTextReader {
    @concurrent static func read(_ data: Data, contentTypes: [UTType]) async throws -> String {
        try Task.checkCancellation()
        let prepared = try CoverUpload.prepare(data: data, contentTypes: contentTypes)
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(data: prepared, options: [:])
        try handler.perform([request])
        try Task.checkCancellation()
        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}
