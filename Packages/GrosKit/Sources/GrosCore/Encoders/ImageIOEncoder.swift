import CoreGraphics
import Foundation
import ImageIO

/// JPEG, HEIC and (when the system supports it) AVIF through ImageIO.
enum ImageIOEncoder {
    static func encode(_ image: CGImage, metadata: CGImageMetadata?, format: ImageFormat, quality: Int) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.utType.identifier as CFString, 1, nil) else {
            throw ConversionError.encodingFailed(format)
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: Double(quality) / 100,
        ]
        CGImageDestinationAddImageAndMetadata(destination, image, metadata, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ConversionError.encodingFailed(format) }
        return data as Data
    }

    static func canWrite(_ format: ImageFormat) -> Bool {
        writableTypes.contains(format.utType.identifier)
    }

    private static let writableTypes: Set<String> = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
}
