import CoreGraphics
import Foundation

/// Picks the encoder for a single-image output format and prepares pixels for it.
enum RasterEncoder {
    static func encode(_ source: SourceImage, as format: ImageFormat, quality: Int) throws -> (Data, Set<ConversionWarning>) {
        switch format {
        case .jpeg, .heic:
            return try encodeWithImageIO(source, as: format, quality: quality)
        case .avif where AVIFEncoder.usesImageIO:
            return try encodeWithImageIO(source, as: format, quality: quality)
        case .avif:
            let pixels = try PixelBuffer(source.image, colorSpace: ColorPolicy.rgbWorkingSpace(for: source.image))
            return (try AVIFEncoder.encodeWithLibavif(pixels, metadata: MetadataBlobs(source.metadata), quality: quality), [])
        case .webp:
            let pixels = try PixelBuffer(source.image, colorSpace: ColorPolicy.rgbWorkingSpace(for: source.image))
            return (try WebPEncoder.encode(pixels, metadata: MetadataBlobs(source.metadata), quality: quality), [])
        case .png:
            let pixels = try PixelBuffer(source.image, colorSpace: ColorPolicy.rgbWorkingSpace(for: source.image))
            let (data, warnings) = try PNGEncoder.encode(pixels, metadata: MetadataBlobs(source.metadata), quality: quality)
            return (data, Set(warnings))
        case .pdf:
            // Multi-page output is assembled by PDFComposer, never through here.
            throw ConversionError.encodingFailed(.pdf)
        }
    }

    private static func encodeWithImageIO(_ source: SourceImage, as format: ImageFormat,
                                          quality: Int) throws -> (Data, Set<ConversionWarning>) {
        var image = source.image
        var warnings: Set<ConversionWarning> = []
        if !format.supportsTransparency && image.hasAlphaChannel {
            if ColorPolicy.hasTransparentPixels(image) { warnings.insert(.transparencyFilled) }
            image = try ColorPolicy.redraw(image, onWhite: true)
        } else if ColorPolicy.needsConversionForImageIO(image) {
            image = try ColorPolicy.redraw(image, onWhite: false)
        }
        return (try ImageIOEncoder.encode(image, metadata: source.metadata, format: format, quality: quality), warnings)
    }
}
