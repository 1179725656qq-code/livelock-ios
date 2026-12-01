import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum StillImageWriterError: LocalizedError {
    case destinationCreationFailed
    case finalizeFailed

    var errorDescription: String? {
        switch self {
        case .destinationCreationFailed:
            return "无法创建静态封面图像输出文件。"
        case .finalizeFailed:
            return "写入实况封面图失败。"
        }
    }
}

enum StillImageMakerNoteWriter {
    /// Writes a cover image (HEIC with JPEG fallback) embedding Apple's `ContentIdentifier` ("17")
    /// inside `kCGImagePropertyMakerAppleDictionary` so Photos pairs it with the `.mov` track.
    static func writeCoverImage(
        _ cgImage: CGImage,
        to url: URL,
        assetUUID: String,
        compressionQuality: Double = 0.92
    ) throws -> URL {
        let supportedTypes = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        let targetType: CFString
        let finalURL: URL

        if supportedTypes.contains(UTType.heic.identifier) {
            targetType = UTType.heic.identifier as CFString
            finalURL = url.deletingPathExtension().appendingPathExtension("heic")
        } else {
            targetType = UTType.jpeg.identifier as CFString
            finalURL = url.deletingPathExtension().appendingPathExtension("jpg")
        }

        if FileManager.default.fileExists(atPath: finalURL.path) {
            try? FileManager.default.removeItem(at: finalURL)
        }

        guard let destination = CGImageDestinationCreateWithURL(finalURL as CFURL, targetType, 1, nil) else {
            throw StillImageWriterError.destinationCreationFailed
        }

        let makerApple: [String: Any] = [
            "17": assetUUID,
            "20": 0
        ]

        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality,
            kCGImagePropertyOrientation: 1,
            kCGImagePropertyMakerAppleDictionary: makerApple
        ]

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw StillImageWriterError.finalizeFailed
        }

        return finalURL
    }
}
