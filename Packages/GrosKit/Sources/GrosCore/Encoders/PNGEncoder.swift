internal import CLodePNG
import Foundation

/// PNG is lossless, so the quality slider means something different here:
/// - 100: lossless. lodepng picks the smallest exact colour type (palette, grey, no alpha...)
///   and the data is deflated with zlib at level 9.
/// - below 100: the image is reduced to a palette of at most 256 colours with dithering
///   (lossy, typically 50-70% smaller). Lower quality means fewer colours. If the result
///   falls below the minimum fidelity for that quality, the PNG is written lossless instead.
enum PNGEncoder {
    static func encode(_ pixels: PixelBuffer, metadata: MetadataBlobs, quality: Int) throws -> (Data, [ConversionWarning]) {
        let icc = ColorPolicy.embeddableICC(pixels.colorSpace)
        guard quality < 100 else {
            return (try encodeLossless(pixels, icc: icc, metadata: metadata), [])
        }
        let result = Quantizer.quantize(pixels, maxColors: colors(for: quality), dither: true)
        guard result.psnr >= minimumPSNR(for: quality) else {
            return (try encodeLossless(pixels, icc: icc, metadata: metadata), [.pngKeptLossless])
        }
        let data = try result.indices.withUnsafeBufferPointer { indices in
            try lodeEncode(indices.baseAddress!, width: pixels.width, height: pixels.height,
                           icc: icc, metadata: metadata) { state in
                state.info_raw.colortype = LCT_PALETTE
                state.info_raw.bitdepth = 8
                for color in result.palette {
                    lodepng_palette_add(&state.info_raw, color.r, color.g, color.b, color.a)
                }
            }
        }
        return (data, [])
    }

    /// 70 and above keep the full 256-colour palette; below that the palette halves every 10 points.
    static func colors(for quality: Int) -> Int {
        guard quality < 70 else { return 256 }
        return max(2, Int(pow(2, 1 + 7 * Double(max(0, quality)) / 70).rounded()))
    }

    /// Minimum PSNR accepted for a palette result: 20 dB at quality 0, 34.85 dB at 99.
    static func minimumPSNR(for quality: Int) -> Double {
        20 + 0.15 * Double(quality)
    }

    private static func encodeLossless(_ pixels: PixelBuffer, icc: Data?, metadata: MetadataBlobs) throws -> Data {
        try lodeEncode(pixels.bytes, width: pixels.width, height: pixels.height, icc: icc, metadata: metadata) { state in
            state.info_raw.colortype = LCT_RGBA
            state.info_raw.bitdepth = 8
        }
    }

    private static func lodeEncode(_ raw: UnsafePointer<UInt8>, width: Int, height: Int, icc: Data?,
                                   metadata: MetadataBlobs, configure: (inout LodePNGState) -> Void) throws -> Data {
        var state = LodePNGState()
        lodepng_state_init(&state)
        defer { lodepng_state_cleanup(&state) }
        configure(&state)
        state.encoder.auto_convert = 1
        state.encoder.zlibsettings.custom_zlib = gros_zlib_compress

        if let icc {
            _ = icc.withUnsafeBytes {
                lodepng_set_icc(&state.info_png, "ICC Profile", $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count))
            }
        }
        if let exif = metadata.exif {
            _ = exif.withUnsafeBytes {
                lodepng_set_exif(&state.info_png, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count))
            }
        }
        if let xmp = metadata.xmp, let text = String(data: xmp, encoding: .utf8) {
            _ = lodepng_add_itext(&state.info_png, "XML:com.adobe.xmp", "", "", text)
        }

        var output: UnsafeMutablePointer<UInt8>?
        var size = 0
        let error = lodepng_encode(&output, &size, raw, UInt32(width), UInt32(height), &state)
        defer { free(output) }
        guard error == 0, let output else { throw ConversionError.encodingFailed(.png) }
        return Data(bytes: output, count: size)
    }
}
