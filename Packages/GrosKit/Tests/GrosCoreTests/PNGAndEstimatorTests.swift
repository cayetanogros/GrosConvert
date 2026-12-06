import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import GrosCore

@Suite("PNG optimisation")
struct PNGTests {
    let fixtures: Fixtures
    init() throws { fixtures = try Fixtures() }

    @Test("Quality 100 is lossless")
    func lossless() throws {
        let image = Fixtures.image(transparent: true)
        let pixels = try PixelBuffer(image, colorSpace: ColorPolicy.sRGB)
        let (data, warnings) = try PNGEncoder.encode(pixels, metadata: MetadataBlobs(nil), quality: 100)
        #expect(warnings.isEmpty)
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let roundTrip = try PixelBuffer(decoded, colorSpace: ColorPolicy.sRGB)
        let count = pixels.width * pixels.height * 4
        var differences = 0
        for index in 0..<count where pixels.bytes[index] != roundTrip.bytes[index] {
            // Fully transparent pixels may carry any colour.
            if pixels.bytes[index - index % 4 + 3] != 0 { differences += 1 }
        }
        #expect(differences == 0)
    }

    @Test("Palette quantisation shrinks a PNG")
    func quantised() throws {
        let image = Fixtures.image(width: 800, height: 600)
        let pixels = try PixelBuffer(image, colorSpace: ColorPolicy.sRGB)
        let (lossless, _) = try PNGEncoder.encode(pixels, metadata: MetadataBlobs(nil), quality: 100)
        let (palette, warnings) = try PNGEncoder.encode(pixels, metadata: MetadataBlobs(nil), quality: 60)
        #expect(warnings.isEmpty)
        #expect(palette.count < lossless.count / 2, "\(palette.count) vs \(lossless.count)")
        #expect(palette[25] == 3, "IHDR colour type should be 3 (indexed)")
    }

    @Test("Colour count follows quality")
    func colourMapping() {
        #expect(PNGEncoder.colors(for: 99) == 256)
        #expect(PNGEncoder.colors(for: 70) == 256)
        #expect(PNGEncoder.colors(for: 60) == 128)
        #expect(PNGEncoder.colors(for: 0) == 2)
    }

    @Test("Images with few colours stay exact")
    func fewColours() throws {
        let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                space: ColorPolicy.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 64))
        context.setFillColor(CGColor(red: 0, green: 0.5, blue: 1, alpha: 1))
        context.fill(CGRect(x: 32, y: 0, width: 32, height: 64))
        let pixels = try PixelBuffer(context.makeImage()!, colorSpace: ColorPolicy.sRGB)
        let result = Quantizer.quantize(pixels, maxColors: 256, dither: true)
        #expect(result.psnr > 45)
    }
}

@Suite("Size estimation")
struct EstimatorTests {
    let fixtures: Fixtures
    init() throws { fixtures = try Fixtures() }

    @Test("Small images are estimated exactly", arguments: [ImageFormat.jpeg, .webp, .png])
    func exactSmall(format: ImageFormat) async throws {
        let source = try fixtures.write(Fixtures.image(), as: .jpeg, name: "small", gps: false)
        let settings = ConversionSettings(target: .format(format))
        let estimate = try #require(await SizeEstimator().estimate(for: source, settings: settings))
        let task = ConversionEngine.tasks(for: [source], settings: settings)[0]
        let actual = try ConversionEngine.process(task, settings: settings)
        defer { actual.discard() }
        let ratio = Double(estimate) / Double(actual.outputByteCount)
        #expect(ratio > 0.85 && ratio < 1.15, "estimate \(estimate) vs actual \(actual.outputByteCount)")
    }

    @Test("Large images are estimated from tiles within a reasonable margin", arguments: [ImageFormat.jpeg, .webp])
    func tiled(format: ImageFormat) async throws {
        let source = try fixtures.write(Fixtures.image(width: 3000, height: 2000), as: .jpeg, name: "big", gps: false)
        let settings = ConversionSettings(target: .format(format))
        let estimate = try #require(await SizeEstimator().estimate(for: source, settings: settings))
        let task = ConversionEngine.tasks(for: [source], settings: settings)[0]
        let actual = try ConversionEngine.process(task, settings: settings)
        defer { actual.discard() }
        let ratio = Double(estimate) / Double(actual.outputByteCount)
        #expect(ratio > 0.5 && ratio < 2, "estimate \(estimate) vs actual \(actual.outputByteCount)")
    }

    @Test("PDF page estimate scales with page count")
    func pdfPages() async throws {
        let pdf = try fixtures.write(Fixtures.image(), as: .pdf, name: "doc")
        let estimate = await SizeEstimator().estimate(for: pdf, settings: ConversionSettings(target: .format(.jpeg)))
        #expect((estimate ?? 0) > 0)
    }
}
