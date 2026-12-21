import CoreTransferable
import Foundation
import ImageIO
import PhotosUI
import SwiftUI // PhotosPickerItem lives in the PhotosUI + SwiftUI overlay
import UniformTypeIdentifiers
import Vision

/// Only the recognized text leaves the picker; Uni neither retains nor uploads the original.
nonisolated struct PhotoRecipeText: Transferable, Sendable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            // The URL only lives for the representation's import callback.
            let text = try await recognize(in: received.file)
            return Self(text: text)
        }
    }

    static func read(from item: PhotosPickerItem) async throws -> String {
        do {
            guard let image = try await item.loadTransferable(type: Self.self) else {
                throw unreadablePhoto
            }
            return image.text
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw unreadablePhoto
        }
    }

    private static var unreadablePhoto: ImportFailure {
        ImportFailure(code: "photo_unreadable", message: "Choose another photo with the recipe text in focus.")
    }

    @concurrent
    private static func recognize(in url: URL) async throws -> String {
        try Task.checkCancellation()
        let options = [kCGImageSourceShouldCache as String: false] as CFDictionary
        let thumbnail = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: 2_400
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail) else {
            throw unreadablePhoto
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}