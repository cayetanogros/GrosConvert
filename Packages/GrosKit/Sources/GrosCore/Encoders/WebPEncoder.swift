import Foundation
internal import libwebp

/// Lossy WebP through libwebp, with ICC, EXIF and XMP added as RIFF chunks via libwebpmux.
enum WebPEncoder {
    static func encode(_ pixels: PixelBuffer, metadata: MetadataBlobs, quality: Int) throws -> Data {
        var config = WebPConfig()
        guard WebPConfigInit(&config) != 0 else { throw ConversionError.encodingFailed(.webp) }
        config.quality = Float(quality)
        config.alpha_quality = Int32(quality)
        config.method = 4 // 0 fastest ... 6 smallest; 4 is libwebp's default balance
        config.thread_level = 1

        var picture = WebPPicture()
        guard WebPPictureInit(&picture) != 0 else { throw ConversionError.encodingFailed(.webp) }
        defer { WebPPictureFree(&picture) }
        picture.use_argb = 0 // import straight to YUV: lossy encoding needs no extra ARGB copy
        picture.width = Int32(pixels.width)
        picture.height = Int32(pixels.height)
        let imported = pixels.hasTransparency
            ? WebPPictureImportRGBA(&picture, pixels.bytes, Int32(pixels.bytesPerRow))
            : WebPPictureImportRGBX(&picture, pixels.bytes, Int32(pixels.bytesPerRow))
        guard imported != 0 else { throw ConversionError.encodingFailed(.webp) }

        var writer = WebPMemoryWriter()
        WebPMemoryWriterInit(&writer)
        defer { WebPMemoryWriterClear(&writer) }
        let encoded = withUnsafeMutablePointer(to: &writer) { writerPointer -> Int32 in
            picture.writer = WebPMemoryWrite
            picture.custom_ptr = UnsafeMutableRawPointer(writerPointer)
            return WebPEncode(&config, &picture)
        }
        guard encoded != 0, let memory = writer.mem else { throw ConversionError.encodingFailed(.webp) }
        let bitstream = Data(bytes: memory, count: writer.size)

        let icc = ColorPolicy.embeddableICC(pixels.colorSpace)
        guard icc != nil || metadata.exif != nil || metadata.xmp != nil else { return bitstream }
        return try addChunks(to: bitstream, icc: icc, exif: metadata.exif, xmp: metadata.xmp)
    }

    private static func addChunks(to bitstream: Data, icc: Data?, exif: Data?, xmp: Data?) throws -> Data {
        try bitstream.withUnsafeBytes { raw in
            var image = WebPData(bytes: raw.bindMemory(to: UInt8.self).baseAddress, size: raw.count)
            guard let mux = WebPMuxCreate(&image, 1) else { throw ConversionError.encodingFailed(.webp) }
            defer { WebPMuxDelete(mux) }
            for (fourCC, payload) in [("ICCP", icc), ("EXIF", exif), ("XMP ", xmp)] {
                guard let payload else { continue }
                let status = payload.withUnsafeBytes { chunkRaw -> WebPMuxError in
                    var chunk = WebPData(bytes: chunkRaw.bindMemory(to: UInt8.self).baseAddress, size: chunkRaw.count)
                    return WebPMuxSetChunk(mux, fourCC, &chunk, 1)
                }
                guard status == WEBP_MUX_OK else { throw ConversionError.encodingFailed(.webp) }
            }
            var output = WebPData()
            guard WebPMuxAssemble(mux, &output) == WEBP_MUX_OK, let bytes = output.bytes else {
                throw ConversionError.encodingFailed(.webp)
            }
            defer { WebPDataClear(&output) }
            return Data(bytes: bytes, count: output.size)
        }
    }
}
