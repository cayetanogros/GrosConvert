import CoreGraphics
import Foundation
import ImageIO

/// A decoded raster ready to encode: orientation already applied to the pixels,
/// metadata without GPS and with orientation reset to "up".
struct SourceImage {
    let image: CGImage
    let metadata: CGImageMetadata?
    /// Dots per inch from the original metadata, used for PDF page size.
    let dpi: CGFloat

    var pixelCount: Int { image.width * image.height }
}

enum ImageLoader {
    /// Page resolution when a PDF page becomes an image (2x of 72 dpi, sharp on Retina screens).
    static let pdfRenderScale: CGFloat = 2

    static func load(_ url: URL) throws -> SourceImage {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              CGImageSourceGetCount(source) > 0 else {
            throw ConversionError.unreadable
        }
        return try load(source)
    }

    static func load(_ source: CGImageSource) throws -> SourceImage {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        guard let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw ConversionError.unreadable
        }
        // Decode once, up front: later steps draw the image more than once.
        let decodeOptions = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let image: CGImage?
        if orientation == 1 {
            image = CGImageSourceCreateImageAtIndex(source, index, decodeOptions)
        } else {
            // The thumbnail API at full size applies the EXIF orientation to the pixels.
            // It costs an extra copy, so it is only used when the image is rotated.
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(width, height),
                kCGImageSourceShouldCacheImmediately: true,
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, index, thumbnailOptions as CFDictionary)
        }
        guard let image else { throw ConversionError.unreadable }
        let dpi = (properties[kCGImagePropertyDPIWidth] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 72
        return SourceImage(
            image: image,
            metadata: MetadataSanitizer.sanitized(CGImageSourceCopyMetadataAtIndex(source, index, nil)),
            dpi: dpi > 0 ? dpi : 72
        )
    }

    /// Renders one PDF page (0-based) on white at `pdfRenderScale`.
    static func renderPage(_ page: CGPDFPage) throws -> SourceImage {
        let box = page.getBoxRect(.cropBox)
        let rotation = ((page.rotationAngle % 360) + 360) % 360
        let size = rotation == 90 || rotation == 270 ? CGSize(width: box.height, height: box.width) : box.size
        let width = max(1, Int((size.width * pdfRenderScale).rounded()))
        let height = max(1, Int((size.height * pdfRenderScale).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw ConversionError.unreadable }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.scaleBy(x: pdfRenderScale, y: pdfRenderScale)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { throw ConversionError.unreadable }
        return SourceImage(image: image, metadata: nil, dpi: 72 * pdfRenderScale)
    }
}

enum MetadataSanitizer {
    /// Removes every GPS tag (EXIF and XMP) and marks the orientation as "up",
    /// because the pixels were already rotated. Everything else is kept.
    static func sanitized(_ metadata: CGImageMetadata?) -> CGImageMetadata? {
        guard let metadata, let mutable = CGImageMetadataCreateMutableCopy(metadata) else { return nil }
        var gpsPaths: [String] = []
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, tag in
            if let name = CGImageMetadataTagCopyName(tag) as String?, name.hasPrefix("GPS") {
                gpsPaths.append(path as String)
            }
            return true
        }
        for path in gpsPaths {
            CGImageMetadataRemoveTagWithPath(mutable, nil, path as CFString)
        }
        CGImageMetadataSetValueMatchingImageProperty(
            mutable, kCGImagePropertyTIFFDictionary, kCGImagePropertyOrientation, 1 as CFNumber)
        // Pixel dimensions may be stale after rotation; ImageIO writes the real ones.
        for path in ["exif:PixelXDimension", "exif:PixelYDimension", "tiff:ImageWidth", "tiff:ImageLength"] {
            CGImageMetadataRemoveTagWithPath(mutable, nil, path as CFString)
        }
        return mutable
    }
}
