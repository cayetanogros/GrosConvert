import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import GrosCore

@Suite("Conversion engine", .serialized)
struct ConversionEngineTests {
    let fixtures: Fixtures
    init() throws { fixtures = try Fixtures() }

    private func run(_ url: URL, to target: OutputTarget, quality: Int? = nil) throws -> (ConversionResult, [URL]) {
        var settings = ConversionSettings(target: target)
        if let quality { settings.sliderQuality = quality }
        let task = ConversionEngine.tasks(for: [url], settings: settings)[0]
        let result = try ConversionEngine.process(task, settings: settings)
        return (result, try result.commit())
    }

    static let rasterFormats: [ImageFormat] = [.jpeg, .png, .webp, .heic, .avif]

    @Test("Every raster input converts to every raster output", arguments: rasterFormats, rasterFormats)
    func matrix(input: ImageFormat, output: ImageFormat) throws {
        let source = try fixtures.write(Fixtures.image(), as: input, name: "in-\(input.rawValue)", gps: false)
        let (_, urls) = try run(source, to: .format(output))
        #expect(urls.count == 1)
        let url = try #require(urls.first)
        #expect(url.lastPathComponent == "in-\(input.rawValue)-min.\(output.fileExtension)")
        #expect(ImageFormat(contentsOf: url) == output)
        let decoded = try #require(Fixtures.decoded(url))
        #expect(decoded.width == 400 && decoded.height == 300)
    }

    @Test("GPS is removed, the rest of the metadata stays", arguments: [ImageFormat.jpeg, .heic, .png, .avif, .webp])
    func gpsRemoved(output: ImageFormat) throws {
        let source = try fixtures.write(Fixtures.image(), as: .jpeg, name: "gps")
        #expect(Fixtures.properties(of: source)[kCGImagePropertyGPSDictionary] != nil)
        let (_, urls) = try run(source, to: .format(output))
        let url = try #require(urls.first)
        let properties = Fixtures.properties(of: url)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        let metadata = CGImageSourceCopyMetadataAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)
        let xmp = metadata.flatMap { CGImageMetadataCreateXMPData($0, nil) as Data? }
        #expect(xmp.map { String(decoding: $0, as: UTF8.self).contains("GPSLatitude") } != true)
        let raw = try Data(contentsOf: url)
        #expect(raw.range(of: Data("GrosTest".utf8)) != nil, "camera make should survive")
    }

    @Test("EXIF orientation is applied to the pixels", arguments: [ImageFormat.jpeg, .webp, .png])
    func orientation(output: ImageFormat) throws {
        // Stored landscape with orientation 6 (rotate 90 degrees clockwise to display).
        let source = try fixtures.write(Fixtures.markedImage(width: 200, height: 100), as: .jpeg,
                                        name: "rotated", orientation: 6, gps: false)
        let (_, urls) = try run(source, to: .format(output), quality: 95)
        let url = try #require(urls.first)
        let decoded = try #require(Fixtures.decoded(url))
        #expect(decoded.width == 100 && decoded.height == 200)
        let orientationValue = Fixtures.properties(of: url)[kCGImagePropertyOrientation] as? Int
        #expect(orientationValue == nil || orientationValue == 1)
        // After a clockwise turn the red top-left quadrant ends up top-right.
        let topRight = Fixtures.pixel(decoded, x: 75, y: 50)
        let topLeft = Fixtures.pixel(decoded, x: 25, y: 50)
        #expect(topRight.r > 200 && topRight.b < 60)
        #expect(topLeft.b > 200 && topLeft.r < 60)
    }

    @Test("Transparency: kept where possible, filled with white and flagged for JPG")
    func transparency() throws {
        let source = try fixtures.write(Fixtures.image(transparent: true), as: .png, name: "alpha", gps: false)
        let (jpegResult, jpegURLs) = try run(source, to: .format(.jpeg))
        #expect(jpegResult.warnings.contains(.transparencyFilled))
        let jpeg = try #require(Fixtures.decoded(jpegURLs[0]))
        let centre = Fixtures.pixel(jpeg, x: 200, y: 150)
        #expect(centre.r > 240 && centre.g > 240 && centre.b > 240)

        for format in [ImageFormat.webp, .png, .heic, .avif] {
            let (result, urls) = try run(source, to: .format(format))
            #expect(!result.warnings.contains(.transparencyFilled))
            let decoded = try #require(Fixtures.decoded(urls[0]))
            #expect(Fixtures.pixel(decoded, x: 200, y: 150).a < 10, "\(format) should stay transparent")
        }
    }

    @Test("Opaque PNG to JPG raises no transparency warning")
    func opaquePNG() throws {
        let source = try fixtures.write(Fixtures.image(), as: .png, name: "opaque", gps: false)
        let (result, _) = try run(source, to: .format(.jpeg))
        #expect(result.warnings.isEmpty)
    }

    @Test("Display P3 profile is preserved", arguments: [ImageFormat.jpeg, .png, .webp, .heic])
    func colorProfile(output: ImageFormat) throws {
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let source = try fixtures.write(Fixtures.image(colorSpace: p3), as: .png, name: "p3", gps: false)
        let (_, urls) = try run(source, to: .format(output))
        let decoded = try #require(Fixtures.decoded(urls[0]))
        // Palette PNGs decode as an indexed space on top of the embedded profile.
        let space = decoded.colorSpace?.model == .indexed ? decoded.colorSpace?.baseColorSpace : decoded.colorSpace
        #expect(space?.name == CGColorSpace.displayP3, "got \(String(describing: space))")
    }

    @Test("Keep format only compresses")
    func keepFormat() throws {
        let source = try fixtures.write(Fixtures.image(width: 1200, height: 900), as: .jpeg, name: "keep", gps: false)
        let (result, urls) = try run(source, to: .keepFormat, quality: 60)
        #expect(urls[0].lastPathComponent == "keep-min.jpg")
        #expect(result.outputByteCount < result.originalByteCount)
    }

    @Test("Never overwrites: numbering instead")
    func numbering() throws {
        let source = try fixtures.write(Fixtures.image(), as: .jpeg, name: "foto", gps: false)
        let first = try run(source, to: .format(.webp)).1[0]
        let second = try run(source, to: .format(.webp)).1[0]
        let third = try run(source, to: .format(.webp)).1[0]
        #expect(first.lastPathComponent == "foto-min.webp")
        #expect(second.lastPathComponent == "foto-min-2.webp")
        #expect(third.lastPathComponent == "foto-min-3.webp")
    }

    private func process(_ url: URL, _ settings: ConversionSettings) throws -> [URL] {
        try ConversionEngine.process(ConversionEngine.tasks(for: [url], settings: settings)[0], settings: settings).commit()
    }

    private func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: fixtures.directory.path).sorted()
    }

    @Test("Overwrite replaces the original, keeping its name and permissions")
    func overwrite() throws {
        let written = try fixtures.write(Fixtures.image(width: 800, height: 600), as: .jpeg, name: "foto", gps: false)
        let source = fixtures.directory.appendingPathComponent("foto.JPEG")
        try FileManager.default.moveItem(at: written, to: source)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: source.path)
        let before = try Data(contentsOf: source).count
        #expect(try process(source, ConversionSettings(keepFormatQuality: 40, overwritesOriginal: true)) == [source])
        #expect(try files() == ["foto.JPEG"])
        #expect(try Data(contentsOf: source).count < before)
        #expect(Fixtures.decoded(source)?.width == 800)
        let mode = try FileManager.default.attributesOfItem(atPath: source.path)[.posixPermissions] as? Int
        #expect(mode == 0o640)
    }

    @Test("Overwrite leaves the original alone when the format changes")
    func overwriteOtherFormat() throws {
        let source = try fixtures.write(Fixtures.image(), as: .png, name: "foto", gps: false)
        let before = try Data(contentsOf: source)
        _ = try process(source, ConversionSettings(target: .format(.webp), overwritesOriginal: true))
        #expect(try files() == ["foto-min.webp", "foto.png"])
        #expect(try Data(contentsOf: source) == before)
    }

    @Test("Overwrite follows symlinks and refuses read-only files")
    func overwriteSpecialFiles() throws {
        let settings = ConversionSettings(keepFormatQuality: 40, overwritesOriginal: true)
        let source = try fixtures.write(Fixtures.image(), as: .jpeg, name: "foto", gps: false)
        let link = fixtures.directory.appendingPathComponent("link.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        let before = try Data(contentsOf: source)
        _ = try process(link, settings)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == source.path)
        let compressed = try Data(contentsOf: source)
        #expect(compressed != before)

        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: source.path)
        #expect(throws: ConversionError.self) { try process(source, settings) }
        #expect(try Data(contentsOf: source) == compressed)
    }

    @Test("Output folder: new files go there; a missing folder fails")
    func outputFolder() throws {
        let source = try fixtures.write(Fixtures.image(), as: .jpeg, name: "foto", gps: false)
        let folder = fixtures.directory.appendingPathComponent("salida", isDirectory: true)
        var settings = ConversionSettings(target: .format(.webp), outputFolder: folder)
        #expect(throws: ConversionError.self) { try process(source, settings) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(try process(source, settings).map(\.lastPathComponent) == ["foto-min.webp"])
        settings.overwritesOriginal = true // still a new file: the format changes
        #expect(try process(source, settings).map(\.lastPathComponent) == ["foto-min-2.webp"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
        #expect(try files() == ["foto.jpg", "salida"])
    }

    @Test("Custom suffix")
    func suffix() throws {
        let source = try fixtures.write(Fixtures.image(), as: .jpeg, name: "foto", gps: false)
        var settings = ConversionSettings(target: .format(.png))
        settings.suffix = "_web"
        let task = ConversionEngine.tasks(for: [source], settings: settings)[0]
        let urls = try ConversionEngine.process(task, settings: settings).commit()
        #expect(urls[0].lastPathComponent == "foto_web.png")
    }

    @Test("Several images become one PDF, one page per image, in order")
    func imagesToPDF() throws {
        let a = try fixtures.write(Fixtures.image(width: 300, height: 200), as: .jpeg, name: "a", gps: false)
        let b = try fixtures.write(Fixtures.image(width: 200, height: 300, transparent: true), as: .png, name: "b", gps: false)
        let c = try fixtures.write(Fixtures.image(width: 250, height: 250), as: .webp, name: "c", gps: false)
        let settings = ConversionSettings(target: .format(.pdf))
        let tasks = ConversionEngine.tasks(for: [a, b, c], settings: settings)
        #expect(tasks.count == 1)
        let urls = try ConversionEngine.process(tasks[0], settings: settings).commit()
        #expect(urls.map(\.lastPathComponent) == ["a-min.pdf"])
        let document = try #require(CGPDFDocument(urls[0] as CFURL))
        #expect(document.numberOfPages == 3)
        let sizes = (1...3).map { document.page(at: $0)!.getBoxRect(.mediaBox).size }
        #expect(sizes == [CGSize(width: 300, height: 200), CGSize(width: 200, height: 300), CGSize(width: 250, height: 250)])
    }

    @Test("Each PDF page becomes its own image")
    func pdfToImages() throws {
        let pdf = try fixtures.write(Fixtures.image(), as: .pdf, name: "doc")
        let (result, urls) = try run(pdf, to: .format(.png))
        #expect(urls.map(\.lastPathComponent) == ["doc-min-p1.png", "doc-min-p2.png"])
        let page = try #require(Fixtures.decoded(urls[0]))
        #expect(page.width == 1190 && page.height == 1684) // A4 at 2x
        #expect(result.outputs.count == 2)
    }

    @Test("PDF compression keeps pages and shrinks images")
    func pdfCompression() throws {
        let pdf = fixtures.directory.appendingPathComponent("big.pdf")
        try fixtures.writePDF(images: [Fixtures.image(width: 1600, height: 1200), Fixtures.image(width: 1600, height: 1200)], to: pdf)
        let (result, urls) = try run(pdf, to: .keepFormat, quality: 40)
        let document = try #require(CGPDFDocument(urls[0] as CFURL))
        #expect(document.numberOfPages == 2)
        #expect(result.outputByteCount < result.originalByteCount)
    }

    @Test("Lower quality gives smaller files", arguments: [ImageFormat.jpeg, .webp, .heic, .avif, .png])
    func qualityMonotonic(format: ImageFormat) throws {
        let source = try fixtures.write(Fixtures.image(width: 800, height: 600), as: .png, name: "q", gps: false)
        let high = try run(source, to: .format(format), quality: 95).0.outputByteCount
        let low = try run(source, to: .format(format), quality: 30).0.outputByteCount
        #expect(low < high, "\(format): \(low) vs \(high)")
    }

    @Test("Larger-than-original results are detected and can be discarded")
    func largerThanOriginal() throws {
        // A heavily compressed JPEG re-encoded at maximum quality grows.
        let image = Fixtures.image(width: 800, height: 600)
        let url = fixtures.directory.appendingPathComponent("tiny.jpg")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.1] as CFDictionary)
        CGImageDestinationFinalize(destination)
        let settings = ConversionSettings(target: .format(.png), qualities: [.png: 100])
        let task = ConversionEngine.tasks(for: [url], settings: settings)[0]
        let result = try ConversionEngine.process(task, settings: settings)
        #expect(result.isLargerThanOriginal)
        result.discard()
        #expect(!FileManager.default.fileExists(atPath: fixtures.directory.appendingPathComponent("tiny-min.png").path))
        #expect(!FileManager.default.fileExists(atPath: result.outputs[0].temporaryURL.path))
    }

    @Test("Unsupported or broken files fail without stopping the batch")
    func batchErrors() async throws {
        let good = try fixtures.write(Fixtures.image(), as: .jpeg, name: "good", gps: false)
        let text = fixtures.directory.appendingPathComponent("notes.txt")
        try Data("hola".utf8).write(to: text)
        let broken = fixtures.directory.appendingPathComponent("broken.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0x00, 0x01]).write(to: broken)
        let settings = ConversionSettings(target: .format(.webp))
        let tasks = ConversionEngine.tasks(for: [text, good, broken], settings: settings)

        let collector = Collector()
        await BatchRunner.run(tasks, settings: settings) { id, update in
            collector.record(id, update)
        }
        let outcomes = collector.final
        #expect(outcomes[tasks[0].id] == "failed")
        #expect(outcomes[tasks[1].id] == "finished")
        #expect(outcomes[tasks[2].id] == "failed")
    }

    @Test("libavif fallback writes valid AVIF")
    func libavifFallback() throws {
        AVIFEncoder.forceLibavif = true
        defer { AVIFEncoder.forceLibavif = false }
        let source = try fixtures.write(Fixtures.image(transparent: true), as: .png, name: "lib")
        let (_, urls) = try run(source, to: .format(.avif))
        #expect(ImageFormat(contentsOf: urls[0]) == .avif)
        let decoded = try #require(Fixtures.decoded(urls[0]))
        #expect(decoded.width == 400 && decoded.height == 300)
        #expect(Fixtures.pixel(decoded, x: 200, y: 150).a < 10)
    }

    @Test("Large file stays correct (memory path smoke test)")
    func largeImage() throws {
        let source = try fixtures.write(Fixtures.image(width: 6000, height: 4000), as: .jpeg, name: "large", gps: false)
        let (result, urls) = try run(source, to: .format(.webp))
        #expect(result.outputByteCount > 0)
        let decoded = try #require(Fixtures.decoded(urls[0]))
        #expect(decoded.width == 6000)
    }
}

/// Thread-safe sink for batch updates.
final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [UUID: String] = [:]

    func record(_ id: UUID, _ update: BatchRunner.Update) {
        lock.lock()
        defer { lock.unlock() }
        switch update {
        case .finished(let result):
            states[id] = "finished"
            result.discard()
        case .failed: states[id] = "failed"
        default: break
        }
    }

    var final: [UUID: String] {
        lock.lock()
        defer { lock.unlock() }
        return states
    }
}
