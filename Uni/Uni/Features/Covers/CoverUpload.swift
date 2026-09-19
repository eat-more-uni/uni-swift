import Foundation
import ImageIO
import UniformTypeIdentifiers
import UIKit

nonisolated enum CoverError: Error, Equatable {
    case fileTooLarge
    case notImage
    case encodingFailed
}

extension CoverError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .fileTooLarge:
            "Cover images must be 10 MB or smaller."
        case .notImage:
            "Choose an image file."
        case .encodingFailed:
            "The selected image could not be prepared."
        }
    }
}

nonisolated enum CoverUpload {
    static let maxByteCount = 10 * 1_024 * 1_024
    static let maxPixelSize = 2_048

    static func path(userID: UUID, recipeID: UUID) -> String {
        "\(userID.uuidString.lowercased())/"
            + "\(recipeID.uuidString.lowercased())/cover.jpg"
    }

    static func validate(byteCount: Int, contentTypes: [UTType]) throws {
        guard contentTypes.contains(where: { $0.conforms(to: .image) }) else {
            throw CoverError.notImage
        }
        guard byteCount <= maxByteCount else {
            throw CoverError.fileTooLarge
        }
    }

    static func prepare(data: Data, contentTypes: [UTType]) throws -> Data {
        try validate(byteCount: data.count, contentTypes: contentTypes)

        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw CoverError.notImage
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            options as CFDictionary
        ) else {
            throw CoverError.notImage
        }
        guard let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.8) else {
            throw CoverError.encodingFailed
        }
        return jpeg
    }
}
