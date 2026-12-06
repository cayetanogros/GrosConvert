import Accelerate
import CoreGraphics
import Foundation

/// 8-bit RGBA pixels with straight (non-premultiplied) alpha, the layout libwebp, libavif
/// and lodepng expect. Owns its memory.
final class PixelBuffer {
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let colorSpace: CGColorSpace
    let data: UnsafeMutableRawPointer
    /// True when at least one pixel is not fully opaque.
    let hasTransparency: Bool

    var bytes: UnsafeMutablePointer<UInt8> { data.assumingMemoryBound(to: UInt8.self) }

    /// Converts `image` to tightly packed RGBA8 (no row padding, as lodepng requires) in `colorSpace`.
    init(_ image: CGImage, colorSpace: CGColorSpace) throws {
        var format = vImage_CGImageFormat(
            bitsPerComponent: 8, bitsPerPixel: 32,
            colorSpace: Unmanaged.passUnretained(colorSpace),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            version: 0, decode: nil, renderingIntent: .defaultIntent)
        width = image.width
        height = image.height
        bytesPerRow = width * 4
        guard let pixels = malloc(bytesPerRow * height) else { throw ConversionError.unreadable }
        var buffer = vImage_Buffer(data: pixels, height: vImagePixelCount(height),
                                   width: vImagePixelCount(width), rowBytes: bytesPerRow)
        let error = vImageBuffer_InitWithCGImage(&buffer, &format, nil, image, vImage_Flags(kvImageNoAllocate))
        guard error == kvImageNoError else {
            free(pixels)
            throw ConversionError.unreadable
        }
        data = pixels
        self.colorSpace = colorSpace
        hasTransparency = PixelBuffer.scanTransparency(pixels.assumingMemoryBound(to: UInt8.self),
                                                       width: width, height: height, bytesPerRow: bytesPerRow)
    }

    deinit { free(data) }

    private static func scanTransparency(_ pixels: UnsafePointer<UInt8>, width: Int, height: Int, bytesPerRow: Int) -> Bool {
        for y in 0..<height {
            let row = pixels + y * bytesPerRow
            var x = 3
            let end = width * 4
            while x < end {
                if row[x] != 255 { return true }
                x += 4
            }
        }
        return false
    }
}

enum ColorPolicy {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// RGB images with an ICC profile keep it (Display P3, Adobe RGB...). Anything else
    /// (CMYK, Lab, indexed, no profile) is converted to sRGB.
    static func rgbWorkingSpace(for image: CGImage) -> CGColorSpace {
        guard let space = image.colorSpace, space.model == .rgb, space.copyICCData() != nil else { return sRGB }
        return space
    }

    /// For formats ImageIO writes itself: gray and RGB are fine as they are.
    static func needsConversionForImageIO(_ image: CGImage) -> Bool {
        guard let model = image.colorSpace?.model else { return true }
        return model != .rgb && model != .monochrome
    }

    static func isSRGB(_ space: CGColorSpace) -> Bool {
        space.name == CGColorSpace.sRGB
    }

    /// The ICC profile to embed, or nil when the space is plain sRGB (the default everywhere).
    static func embeddableICC(_ space: CGColorSpace) -> Data? {
        isSRGB(space) ? nil : space.copyICCData() as Data?
    }

    /// Redraws `image` in its own RGB/gray space (or sRGB for anything else).
    /// `onWhite` fills transparency with white, for formats without alpha.
    static func redraw(_ image: CGImage, onWhite: Bool) throws -> CGImage {
        let source = image.colorSpace
        let space: CGColorSpace
        let info: CGImageAlphaInfo
        if onWhite, let source, source.model == .monochrome {
            space = source
            info = .none
        } else {
            space = source?.model == .rgb ? source! : sRGB
            info = onWhite ? .noneSkipLast : .premultipliedLast
        }
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: info.rawValue) else {
            throw ConversionError.unreadable
        }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        if onWhite {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(rect)
        }
        context.interpolationQuality = .none
        context.draw(image, in: rect)
        guard let result = context.makeImage() else { throw ConversionError.unreadable }
        return result
    }

    /// True when some pixel is not fully opaque. Scans in strips so memory stays small.
    static func hasTransparentPixels(_ image: CGImage) -> Bool {
        guard image.hasAlphaChannel else { return false }
        let stripHeight = 256
        guard let context = CGContext(data: nil, width: image.width, height: stripHeight, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: sRGB,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return true }
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var top = 0
        while top < image.height {
            let rows = min(stripHeight, image.height - top)
            context.clear(CGRect(x: 0, y: 0, width: image.width, height: stripHeight))
            // Quartz's origin is bottom-left: shift the image so rows top..<top+rows land in the strip.
            let y = CGFloat(stripHeight - image.height + top)
            context.draw(image, in: CGRect(x: 0, y: y, width: CGFloat(image.width), height: CGFloat(image.height)))
            for row in 0..<rows {
                let line = pixels + row * image.width * 4
                var x = 3
                while x < image.width * 4 {
                    if line[x] != 255 { return true }
                    x += 4
                }
            }
            top += rows
        }
        return false
    }
}

extension CGImage {
    var hasAlphaChannel: Bool {
        switch alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly: true
        default: false
        }
    }
}
