import CoreGraphics
import Foundation

/// Predicts output size without processing whole files, so the slider can update live.
/// Small images are encoded whole (exact). Large ones are sampled with full-resolution
/// tiles, whose bytes-per-pixel is extrapolated to the full image. Decoded samples are
/// cached, so moving the slider only re-encodes the tiles.
public actor SizeEstimator {
    public init() {}

    private final class Sample: @unchecked Sendable {
        /// Either the whole image (exact) or a few tiles.
        let images: [SourceImage]
        let sampledPixels: Int
        let totalPixels: Int
        let metadataBytes: Int
        let pageCount: Int

        init(images: [SourceImage], totalPixels: Int, metadataBytes: Int, pageCount: Int) {
            self.images = images
            sampledPixels = images.reduce(0) { $0 + $1.pixelCount }
            self.totalPixels = totalPixels
            self.metadataBytes = metadataBytes
            self.pageCount = pageCount
        }

        var isExact: Bool { sampledPixels == totalPixels }
    }

    private struct Key: Hashable {
        let url: URL
        let modified: Date?
    }

    private struct PDFKey: Hashable {
        let key: Key
        let quality: Int
    }

    private static let exactLimit = 1_500_000 // pixels
    private static let tileSide = 640
    private static let cacheLimit = 48

    private var samples: [Key: Sample] = [:]
    private var order: [Key] = []
    private var pdfSizes: [PDFKey: Int64] = [:]

    /// Estimated size in bytes of what `url` will produce, or nil if it cannot be estimated.
    /// For images that will be combined into a PDF, it is this image's share of the PDF.
    public nonisolated func estimate(for url: URL, settings: ConversionSettings) async -> Int64? {
        guard let input = ImageFormat(contentsOf: url) else { return nil }
        let output = settings.target.resolved(for: input)
        let quality = settings.quality(for: output)
        let key = Key(url: url, modified: try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)

        if input == .pdf && output == .pdf {
            return await estimatePDFCompression(url, key: key, quality: quality)
        }
        guard let sample = await sample(for: key, input: input) else { return nil }
        if Task.isCancelled { return nil }
        // Images inside a PDF are embedded as JPEG.
        let encodeFormat = output == .pdf ? ImageFormat.jpeg : output
        var bytes = 0
        for image in sample.images {
            guard let (data, _) = try? RasterEncoder.encode(image, as: encodeFormat, quality: quality) else { return nil }
            bytes += data.count
            if Task.isCancelled { return nil }
        }
        let perImage: Double
        if sample.isExact {
            perImage = Double(bytes)
        } else {
            perImage = Double(bytes) / Double(max(1, sample.sampledPixels)) * Double(sample.totalPixels)
                + Double(sample.metadataBytes)
        }
        let pdfOverhead = output == .pdf ? 1_200.0 : 0
        return Int64((perImage + pdfOverhead) * Double(sample.pageCount))
    }

    private func sample(for key: Key, input: ImageFormat) -> Sample? {
        if let cached = samples[key] {
            order.removeAll { $0 == key }
            order.append(key)
            return cached
        }
        guard let sample = try? Self.makeSample(key.url, input: input) else { return nil }
        samples[key] = sample
        order.append(key)
        if order.count > Self.cacheLimit {
            samples[order.removeFirst()] = nil
        }
        return sample
    }

    private static func makeSample(_ url: URL, input: ImageFormat) throws -> Sample {
        try autoreleasepool {
            if input == .pdf {
                // Page 1 rendered whole, multiplied by the page count.
                let document = try PDFComposer.document(at: url)
                guard let page = document.page(at: 1) else { throw ConversionError.unreadable }
                let image = try ImageLoader.renderPage(page)
                return Sample(images: [image], totalPixels: image.pixelCount, metadataBytes: 0,
                              pageCount: document.numberOfPages)
            }
            let source = try ImageLoader.load(url)
            if source.pixelCount <= exactLimit {
                return Sample(images: [source], totalPixels: source.pixelCount, metadataBytes: 0, pageCount: 1)
            }
            let blobs = MetadataBlobs(source.metadata)
            let metadataBytes = (blobs.exif?.count ?? 0) + (blobs.xmp?.count ?? 0)
            let tiles = try tileRects(width: source.image.width, height: source.image.height).map { rect in
                SourceImage(image: try copy(source.image, rect: rect), metadata: nil, dpi: source.dpi)
            }
            return Sample(images: tiles, totalPixels: source.pixelCount, metadataBytes: metadataBytes, pageCount: 1)
        }
    }

    /// Two tiles at different spots: the centre and one off-centre, to catch sky and detail.
    private static func tileRects(width: Int, height: Int) -> [CGRect] {
        let w = min(tileSide, width), h = min(tileSide, height)
        let centres = [(0.5, 0.5), (0.3, 0.7)]
        return centres.map { cx, cy in
            let x = min(max(0, Int(Double(width) * cx) - w / 2), width - w)
            let y = min(max(0, Int(Double(height) * cy) - h / 2), height - h)
            return CGRect(x: x, y: y, width: w, height: h)
        }
    }

    /// Copies the pixels so the full image can be released (cropping alone keeps it alive).
    private static func copy(_ image: CGImage, rect: CGRect) throws -> CGImage {
        guard let cropped = image.cropping(to: rect) else { throw ConversionError.unreadable }
        return try ColorPolicy.redraw(cropped, onWhite: false)
    }

    private nonisolated func estimatePDFCompression(_ url: URL, key: Key, quality: Int) async -> Int64? {
        let pdfKey = PDFKey(key: key, quality: quality)
        if let cached = await cachedPDFSize(pdfKey) { return cached }
        // Too big to recompress on every slider move.
        guard ConversionEngine.fileSize(url) <= 30 << 20 else { return nil }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("estimate-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (try? PDFComposer.compressPDF(url, quality: quality, to: temporary, progress: { _ in })) != nil else {
            return nil
        }
        let size = ConversionEngine.fileSize(temporary)
        await storePDFSize(size, for: pdfKey)
        return size
    }

    private func cachedPDFSize(_ key: PDFKey) -> Int64? { pdfSizes[key] }
    private func storePDFSize(_ size: Int64, for key: PDFKey) { pdfSizes[key] = size }

    /// Drops cached samples, for example when the list is cleared.
    public func reset() {
        samples.removeAll()
        order.removeAll()
        pdfSizes.removeAll()
    }
}
