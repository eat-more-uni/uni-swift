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
        "\(userID.uuidString.lowercased())/\(recipeID.uuidString.lowercased())/cover.jpg"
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
        try prepare(data: data, contentTypes: contentTypes, cropFourByThree: false)
    }

    static func prepareImportedCover(
        data: Data,
        contentTypes: [UTType],
        sourceURL: String
    ) throws -> Data {
        let host = URL(string: sourceURL)?.host()?.lowercased()
        return try prepare(
            data: data,
            contentTypes: contentTypes,
            cropFourByThree: host == "instagram.com" || host == "www.instagram.com"
        )
    }

    private static func prepare(
        data: Data,
        contentTypes: [UTType],
        cropFourByThree: Bool
    ) throws -> Data {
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
        let prepared: CGImage
        if cropFourByThree {
            let scale = min(image.width / 4, image.height / 3)
            if scale > 0 {
                let width = 4 * scale
                let height = 3 * scale
                let rect = CGRect(
                    x: CGFloat((image.width - width) / 2),
                    y: CGFloat((image.height - height) / 2),
                    width: CGFloat(width),
                    height: CGFloat(height)
                )
                guard let cropped = image.cropping(to: rect) else {
                    throw CoverError.encodingFailed
                }
                prepared = cropped
            } else {
                prepared = image
            }
        } else {
            prepared = image
        }
        guard let jpeg = UIImage(cgImage: prepared).jpegData(compressionQuality: 0.8)
        else { throw CoverError.encodingFailed }
        return jpeg
    }
}
