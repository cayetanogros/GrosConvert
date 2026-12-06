import CoreGraphics
import Foundation
import ImageIO
import Quartz

enum PDFComposer {
    /// One page per image, in order. Opaque images are embedded as JPEG at `quality`
    /// (Quartz passes the JPEG stream through untouched); transparent ones losslessly.
    /// Pages are sized from the image's DPI, so a 300 dpi scan becomes its real paper size.
    static func makePDF(from urls: [URL], quality: Int, to destination: URL,
                        progress: (Double) -> Void) throws {
        guard let context = CGContext(destination as CFURL, mediaBox: nil, nil) else {
            throw ConversionError.writeFailed(destination.path)
        }
        defer { context.closePDF() }
        for (index, url) in urls.enumerated() {
            try autoreleasepool {
                try Task.checkCancellation()
                let source = try ImageLoader.load(url)
                let scale = 72 / source.dpi
                var box = CGRect(x: 0, y: 0, width: CGFloat(source.image.width) * scale,
                                 height: CGFloat(source.image.height) * scale)
                context.beginPage(mediaBox: &box)
                context.interpolationQuality = .high
                context.draw(try pageImage(source.image, quality: quality), in: box)
                context.endPage()
            }
            progress(Double(index + 1) / Double(urls.count))
        }
    }

    private static func pageImage(_ image: CGImage, quality: Int) throws -> CGImage {
        if ColorPolicy.hasTransparentPixels(image) { return image }
        let opaque = image.hasAlphaChannel || ColorPolicy.needsConversionForImageIO(image)
            ? try ColorPolicy.redraw(image, onWhite: true) : image
        let jpeg = try ImageIOEncoder.encode(opaque, metadata: nil, format: .jpeg, quality: quality)
        guard let provider = CGDataProvider(data: jpeg as CFData),
              let embedded = CGImage(jpegDataProviderSource: provider, decode: nil,
                                     shouldInterpolate: true, intent: .defaultIntent) else {
            throw ConversionError.encodingFailed(.pdf)
        }
        return embedded
    }

    /// Recompresses the images inside an existing PDF as JPEG at `quality`. Text and
    /// vector content stay vector. Uses a Quartz filter, like Preview's "Reduce File Size",
    /// but without downscaling.
    static func compressPDF(_ source: URL, quality: Int, to destination: URL,
                            progress: (Double) -> Void) throws {
        guard let document = CGPDFDocument(source as CFURL) else { throw ConversionError.unreadable }
        guard !document.isEncrypted || document.unlockWithPassword("") else { throw ConversionError.unreadable }
        guard document.numberOfPages > 0 else { throw ConversionError.emptyPDF }
        guard let context = CGContext(destination as CFURL, mediaBox: nil, nil) else {
            throw ConversionError.writeFailed(destination.path)
        }
        let filter = QuartzFilter(properties: [
            "FilterType": 1,
            "Name": "GrosConvert",
            "FilterData": [
                "ColorSettings": [
                    "ImageSettings": [
                        "Compression Quality": Double(quality) / 100,
                        "ImageCompression": "ImageJPEGCompress",
                    ],
                ],
            ],
        ])
        _ = filter?.apply(to: context)
        for number in 1...document.numberOfPages {
            try autoreleasepool {
                try Task.checkCancellation()
                guard let page = document.page(at: number) else { return }
                let size = rotatedSize(page)
                var box = CGRect(origin: .zero, size: size)
                context.beginPage(mediaBox: &box)
                context.concatenate(page.getDrawingTransform(.cropBox, rect: box, rotate: 0, preserveAspectRatio: true))
                context.drawPDFPage(page)
                context.endPage()
            }
            progress(Double(number) / Double(document.numberOfPages))
        }
        filter?.remove(from: context)
        context.closePDF()
    }

    static func document(at url: URL) throws -> CGPDFDocument {
        guard let document = CGPDFDocument(url as CFURL) else { throw ConversionError.unreadable }
        guard !document.isEncrypted || document.unlockWithPassword("") else { throw ConversionError.unreadable }
        guard document.numberOfPages > 0 else { throw ConversionError.emptyPDF }
        return document
    }

    private static func rotatedSize(_ page: CGPDFPage) -> CGSize {
        let box = page.getBoxRect(.cropBox)
        let rotation = ((page.rotationAngle % 360) + 360) % 360
        return rotation == 90 || rotation == 270 ? CGSize(width: box.height, height: box.width) : box.size
    }
}
