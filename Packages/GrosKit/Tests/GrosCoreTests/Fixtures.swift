import CoreGraphics
import Foundation
import ImageIO
@testable import GrosCore

/// Builds test images of every input format on the fly, so the suite has no binary blobs.
final class Fixtures {
    let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrosCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Photo-like content: gradients, shapes and noise, optionally with a transparent hole.
    static func image(width: Int = 400, height: Int = 300, transparent: Bool = false,
                      colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let gradient = CGGradient(colorsSpace: colorSpace,
                                  colors: [CGColor(red: 0.9, green: 0.3, blue: 0.1, alpha: 1),
                                           CGColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 1)] as CFArray,
                                  locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            context.setFillColor(CGColor(red: .random(in: 0...1, using: &generator), green: .random(in: 0...1, using: &generator),
                                         blue: .random(in: 0...1, using: &generator), alpha: 1))
            let size = CGFloat.random(in: 2...30, using: &generator)
            context.fillEllipse(in: CGRect(x: .random(in: 0...CGFloat(width), using: &generator),
                                           y: .random(in: 0...CGFloat(height), using: &generator), width: size, height: size))
        }
        if transparent {
            context.clear(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        }
        return context.makeImage()!
    }

    /// An image whose top-left quadrant is red, to check that orientation is applied.
    static func markedImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: height / 2, width: width / 2, height: height / 2)) // top-left in image space
        return context.makeImage()!
    }

    static var gps: [CFString: Any] { [
        kCGImagePropertyGPSLatitude: 40.4168, kCGImagePropertyGPSLatitudeRef: "N",
        kCGImagePropertyGPSLongitude: 3.7038, kCGImagePropertyGPSLongitudeRef: "W",
    ] }

    /// Writes `image` with ImageIO, adding camera EXIF, GPS and an orientation.
    @discardableResult
    func write(_ image: CGImage, as format: ImageFormat, name: String, orientation: Int = 1,
               gps: Bool = true) throws -> URL {
        let url = directory.appendingPathComponent("\(name).\(format.fileExtension)")
        if format == .webp {
            let pixels = try PixelBuffer(image, colorSpace: ColorPolicy.rgbWorkingSpace(for: image))
            try WebPEncoder.encode(pixels, metadata: MetadataBlobs(nil), quality: 90).write(to: url)
            return url
        }
        if format == .pdf {
            try writePDF(images: [image, image], to: url)
            return url
        }
        let destination = CGImageDestinationCreateWithURL(url as CFURL, format.utType.identifier as CFString, 1, nil)!
        var properties: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "GrosTest", kCGImagePropertyTIFFModel: "Unit"],
            kCGImageDestinationLossyCompressionQuality: 0.95,
        ]
        if gps { properties[kCGImagePropertyGPSDictionary] = Fixtures.gps }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ConversionError.encodingFailed(format) }
        return url
    }

    /// A PDF with real text plus one image per page.
    func writePDF(images: [CGImage], to url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        for image in images {
            context.beginPage(mediaBox: &box)
            context.draw(image, in: CGRect(x: 50, y: 300, width: 495, height: 371))
            context.endPage()
        }
        context.closePDF()
    }

    static func properties(of url: URL) -> [CFString: Any] {
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
        return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    }

    static func decoded(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// RGBA of one pixel (x, y from the top-left), in sRGB.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        var data = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return (data[0], data[1], data[2], data[3])
    }
}
