import CoreGraphics
import Foundation
import ImageIO

/// One unit of work: usually one file; several images when they are combined into one PDF.
public struct ConversionTask: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case convert(URL)
        case combineIntoPDF([URL])
    }

    public let id: UUID
    public let kind: Kind

    public init(_ kind: Kind) {
        id = UUID()
        self.kind = kind
    }

    public var inputs: [URL] {
        switch kind {
        case .convert(let url): [url]
        case .combineIntoPDF(let urls): urls
        }
    }
}

/// A file written to a temporary location, waiting to be committed to its final place.
public struct PendingOutput: Sendable {
    public let temporaryURL: URL
    public let directory: URL
    public let baseName: String
    public let fileExtension: String
    public let byteCount: Int64
    /// The file this output replaces, or nil to create a new one.
    public let replacedOriginal: URL?
}

public struct ConversionResult: Sendable {
    public let task: ConversionTask
    public let originalByteCount: Int64
    public let outputs: [PendingOutput]
    public let warnings: Set<ConversionWarning>
    let workDirectory: URL

    public var outputByteCount: Int64 { outputs.reduce(0) { $0 + $1.byteCount } }
    public var replacesOriginal: Bool { outputs.contains { $0.replacedOriginal != nil } }
    public var isLargerThanOriginal: Bool { outputByteCount > originalByteCount }

    /// Moves the outputs to their final place and returns their URLs. Existing files are never
    /// overwritten, except the original itself when the settings asked for it.
    public func commit() throws -> [URL] {
        defer { try? FileManager.default.removeItem(at: workDirectory) }
        return try outputs.map {
            if let original = $0.replacedOriginal {
                return try OutputNamer.replace(original, with: $0.temporaryURL)
            }
            return try OutputNamer.commit($0.temporaryURL, to: $0.directory, baseName: $0.baseName, fileExtension: $0.fileExtension)
        }
    }

    /// Throws the outputs away (for example, to keep the original when the result is bigger).
    public func discard() {
        try? FileManager.default.removeItem(at: workDirectory)
    }
}

public enum ConversionEngine {
    /// Turns dropped files into tasks. With PDF as the target, all images become one PDF
    /// (in the given order) and each PDF is compressed on its own.
    public static func tasks(for urls: [URL], settings: ConversionSettings) -> [ConversionTask] {
        guard settings.target == .format(.pdf) else { return urls.map { ConversionTask(.convert($0)) } }
        var tasks: [ConversionTask] = []
        var images: [URL] = []
        for url in urls {
            if ImageFormat(contentsOf: url) == .pdf {
                tasks.append(ConversionTask(.convert(url)))
            } else {
                images.append(url)
            }
        }
        if !images.isEmpty { tasks.insert(ConversionTask(.combineIntoPDF(images)), at: 0) }
        return tasks
    }

    /// Does the work for one task, writing outputs to a temporary folder on the same volume.
    /// Synchronous and CPU-bound: call it from a background task.
    public static func process(_ task: ConversionTask, settings: ConversionSettings,
                               progress: (Double) -> Void = { _ in }) throws -> ConversionResult {
        let inputs = task.inputs
        guard let first = inputs.first else { throw ConversionError.unsupportedInput }
        var replacedOriginal: URL?
        if case .convert(let url) = task.kind, let format = ImageFormat(contentsOf: url), settings.replacesOriginal(of: format) {
            replacedOriginal = url
        }
        let directory = replacedOriginal?.resolvingSymlinksInPath().deletingLastPathComponent()
            ?? settings.outputFolder ?? first.deletingLastPathComponent()
        let workDirectory = try makeWorkDirectory(near: directory)
        do {
            let originalBytes = inputs.reduce(Int64(0)) { $0 + fileSize($1) }
            let baseName = first.deletingPathExtension().lastPathComponent + settings.suffix
            var outputs: [PendingOutput] = []
            var warnings: Set<ConversionWarning> = []

            func addOutput(_ url: URL, baseName: String, format: ImageFormat) {
                outputs.append(PendingOutput(temporaryURL: url, directory: directory, baseName: baseName,
                                             fileExtension: format.fileExtension, byteCount: fileSize(url),
                                             replacedOriginal: replacedOriginal))
            }

            switch task.kind {
            case .combineIntoPDF(let urls):
                for url in urls where ImageFormat(contentsOf: url) == nil { throw ConversionError.unsupportedInput }
                let temporary = workDirectory.appendingPathComponent("out.pdf")
                try PDFComposer.makePDF(from: urls, quality: settings.quality(for: .pdf), to: temporary, progress: progress)
                addOutput(temporary, baseName: baseName, format: .pdf)

            case .convert(let url):
                guard let inputFormat = ImageFormat(contentsOf: url) else { throw ConversionError.unsupportedInput }
                let outputFormat = settings.target.resolved(for: inputFormat)
                let quality = settings.quality(for: outputFormat)
                switch (inputFormat, outputFormat) {
                case (.pdf, .pdf):
                    let temporary = workDirectory.appendingPathComponent("out.pdf")
                    try PDFComposer.compressPDF(url, quality: quality, to: temporary, progress: progress)
                    addOutput(temporary, baseName: baseName, format: .pdf)

                case (.pdf, _):
                    let document = try PDFComposer.document(at: url)
                    let pages = document.numberOfPages
                    for number in 1...pages {
                        try autoreleasepool {
                            try Task.checkCancellation()
                            guard let page = document.page(at: number) else { throw ConversionError.unreadable }
                            let source = try ImageLoader.renderPage(page)
                            let (data, pageWarnings) = try RasterEncoder.encode(source, as: outputFormat, quality: quality)
                            warnings.formUnion(pageWarnings)
                            let temporary = workDirectory.appendingPathComponent("page\(number).\(outputFormat.fileExtension)")
                            try write(data, to: temporary)
                            addOutput(temporary, baseName: pages == 1 ? baseName : "\(baseName)-p\(number)", format: outputFormat)
                        }
                        progress(Double(number) / Double(pages))
                    }

                case (_, .pdf):
                    let temporary = workDirectory.appendingPathComponent("out.pdf")
                    try PDFComposer.makePDF(from: [url], quality: quality, to: temporary, progress: progress)
                    addOutput(temporary, baseName: baseName, format: .pdf)

                default:
                    try autoreleasepool {
                        let source = try ImageLoader.load(url)
                        progress(0.3)
                        try Task.checkCancellation()
                        let (data, imageWarnings) = try RasterEncoder.encode(source, as: outputFormat, quality: quality)
                        warnings.formUnion(imageWarnings)
                        let temporary = workDirectory.appendingPathComponent("out.\(outputFormat.fileExtension)")
                        try write(data, to: temporary)
                        addOutput(temporary, baseName: baseName, format: outputFormat)
                    }
                    progress(1)
                }
            }
            return ConversionResult(task: task, originalByteCount: originalBytes, outputs: outputs,
                                    warnings: warnings, workDirectory: workDirectory)
        } catch {
            try? FileManager.default.removeItem(at: workDirectory)
            if error is CancellationError { throw ConversionError.cancelled }
            throw error
        }
    }

    /// Peak memory a task needs, so the batch never decodes several huge files at once.
    /// Bytes per pixel were measured on 24 MP photos running four at a time.
    public static func estimatedMemoryCost(of task: ConversionTask, settings: ConversionSettings) -> Int {
        let largest = task.inputs.map { url -> (pixels: Int, format: ImageFormat?) in
            let format = ImageFormat(contentsOf: url)
            if format == .pdf { return (1190 * 1684, format) } // A4 at the render scale
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int else { return (0, format) }
            return (width * height, format)
        }.max { $0.pixels < $1.pixels }
        guard let largest else { return 1 }
        let output = largest.format.map { settings.target.resolved(for: $0) } ?? .jpeg
        let bytesPerPixel: Int
        switch output {
        case .avif: bytesPerPixel = AVIFEncoder.usesImageIO ? 48 : 24
        case .webp, .png: bytesPerPixel = 24
        case .jpeg, .heic, .pdf: bytesPerPixel = 16
        }
        return max(1, largest.pixels * bytesPerPixel)
    }

    static func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    private static func write(_ data: Data, to url: URL) throws {
        do {
            try data.write(to: url)
        } catch {
            throw ConversionError.writeFailed(url.deletingLastPathComponent().path)
        }
    }

    private static func makeWorkDirectory(near directory: URL) throws -> URL {
        let fileManager = FileManager.default
        // Same volume as the destination, so committing is an atomic rename.
        if let url = try? fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                          appropriateFor: directory, create: true) {
            return url
        }
        let fallback = fileManager.temporaryDirectory.appendingPathComponent("GrosConvert-\(UUID().uuidString)")
        do {
            try fileManager.createDirectory(at: fallback, withIntermediateDirectories: true)
        } catch {
            throw ConversionError.writeFailed(fallback.path)
        }
        return fallback
    }
}
