import CoreGraphics
import Foundation
import ImageIO

/// Raw EXIF and XMP payloads for encoders ImageIO does not drive (WebP, libavif, PNG via lodepng).
struct MetadataBlobs {
    /// TIFF-structured EXIF ("II*\0" or "MM\0*" header), without the JPEG "Exif\0\0" prefix.
    let exif: Data?
    /// XMP packet.
    let xmp: Data?

    init(_ metadata: CGImageMetadata?) {
        guard let metadata else {
            exif = nil
            xmp = nil
            return
        }
        xmp = CGImageMetadataCreateXMPData(metadata, nil) as Data?
        exif = MetadataBlobs.exifPayload(metadata)
    }

    /// ImageIO has no API that returns raw EXIF bytes, so encode a 1x1 JPEG with the
    /// metadata and lift its APP1 "Exif" segment.
    private static func exifPayload(_ metadata: CGImageMetadata) -> Data? {
        guard let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: ColorPolicy.sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let pixel = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImageAndMetadata(destination, pixel, metadata, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return app1Exif(in: data as Data)
    }

    static func app1Exif(in jpeg: Data) -> Data? {
        let bytes = [UInt8](jpeg)
        var offset = 2 // skip SOI
        while offset + 4 <= bytes.count, bytes[offset] == 0xFF {
            let marker = bytes[offset + 1]
            if marker == 0xDA || marker == 0xD9 { break } // start of scan / end of image
            let length = Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
            let payloadStart = offset + 4
            let payloadEnd = offset + 2 + length
            guard length >= 2, payloadEnd <= bytes.count else { break }
            if marker == 0xE1, payloadEnd - payloadStart > 6,
               bytes[payloadStart..<payloadStart + 6].elementsEqual([0x45, 0x78, 0x69, 0x66, 0, 0]) {
                return Data(bytes[(payloadStart + 6)..<payloadEnd])
            }
            offset = payloadEnd
        }
        return nil
    }
}
