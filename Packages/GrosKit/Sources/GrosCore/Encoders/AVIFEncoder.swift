import CoreGraphics
import Foundation
import ImageIO
internal import libavif

/// AVIF via ImageIO when the running macOS can write it; otherwise libavif + libaom.
enum AVIFEncoder {
    /// Tests flip this to exercise the libavif path on systems where ImageIO writes AVIF.
    nonisolated(unsafe) static var forceLibavif = false

    static var usesImageIO: Bool { !forceLibavif && ImageIOEncoder.canWrite(.avif) }

    static func encodeWithLibavif(_ pixels: PixelBuffer, metadata: MetadataBlobs, quality: Int) throws -> Data {
        guard let image = avifImageCreate(UInt32(pixels.width), UInt32(pixels.height), 8, AVIF_PIXEL_FORMAT_YUV420) else {
            throw ConversionError.encodingFailed(.avif)
        }
        defer { avifImageDestroy(image) }
        image.pointee.yuvRange = AVIF_RANGE_FULL
        if let icc = ColorPolicy.embeddableICC(pixels.colorSpace) {
            let result = icc.withUnsafeBytes { avifImageSetProfileICC(image, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
            guard result == AVIF_RESULT_OK else { throw ConversionError.encodingFailed(.avif) }
            image.pointee.matrixCoefficients = UInt16(AVIF_MATRIX_COEFFICIENTS_BT601)
        } else {
            image.pointee.colorPrimaries = UInt16(AVIF_COLOR_PRIMARIES_BT709)
            image.pointee.transferCharacteristics = UInt16(AVIF_TRANSFER_CHARACTERISTICS_SRGB)
            image.pointee.matrixCoefficients = UInt16(AVIF_MATRIX_COEFFICIENTS_BT601)
        }
        if let exif = metadata.exif {
            _ = exif.withUnsafeBytes { avifImageSetMetadataExif(image, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        }
        if let xmp = metadata.xmp {
            _ = xmp.withUnsafeBytes { avifImageSetMetadataXMP(image, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        }

        var rgb = avifRGBImage()
        avifRGBImageSetDefaults(&rgb, image)
        rgb.format = AVIF_RGB_FORMAT_RGBA
        rgb.depth = 8
        rgb.pixels = pixels.bytes
        rgb.rowBytes = UInt32(pixels.bytesPerRow)
        rgb.ignoreAlpha = pixels.hasTransparency ? AVIF_FALSE : AVIF_TRUE
        guard avifImageRGBToYUV(image, &rgb) == AVIF_RESULT_OK else { throw ConversionError.encodingFailed(.avif) }

        guard let encoder = avifEncoderCreate() else { throw ConversionError.encodingFailed(.avif) }
        defer { avifEncoderDestroy(encoder) }
        encoder.pointee.quality = Int32(quality)
        encoder.pointee.qualityAlpha = Int32(quality)
        encoder.pointee.speed = 8 // libaom here is built without SIMD, so favour speed
        encoder.pointee.maxThreads = Int32(max(1, ProcessInfo.processInfo.activeProcessorCount / 2))

        var output = avifRWData(data: nil, size: 0)
        defer { avifRWDataFree(&output) }
        guard avifEncoderWrite(encoder, image, &output) == AVIF_RESULT_OK, let bytes = output.data else {
            throw ConversionError.encodingFailed(.avif)
        }
        return Data(bytes: bytes, count: output.size)
    }
}
