import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Formats GrosConvert reads and writes. To add one (GIF, TIFF, SVG...) add a case here,
/// teach `Encoder` how to write it and `SourceDocument` how to read it.
public enum ImageFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case jpeg, png, webp, heic, avif, pdf

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .jpeg: "JPG"
        case .png: "PNG"
        case .webp: "WebP"
        case .heic: "HEIC"
        case .avif: "AVIF"
        case .pdf: "PDF"
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .webp: "webp"
        case .heic: "heic"
        case .avif: "avif"
        case .pdf: "pdf"
        }
    }

    public var utType: UTType {
        switch self {
        case .jpeg: .jpeg
        case .png: .png
        case .webp: .webP
        case .heic: .heic
        case .avif: UTType("public.avif") ?? UTType(filenameExtension: "avif")!
        case .pdf: .pdf
        }
    }

    public var supportsTransparency: Bool { self != .jpeg }

    /// Recommended starting quality for the slider.
    public var recommendedQuality: Int {
        switch self {
        case .jpeg, .webp, .png, .pdf: 80
        case .heic: 75
        case .avif: 70
        }
    }

    /// Detects the format from the file's contents, falling back to its extension.
    public init?(contentsOf url: URL) {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let type = CGImageSourceGetType(source) as String?,
           let format = ImageFormat(typeIdentifier: type) {
            self = format
            return
        }
        if let type = UTType(filenameExtension: url.pathExtension.lowercased()),
           let format = ImageFormat.allCases.first(where: { type.conforms(to: $0.utType) }) {
            self = format
            return
        }
        return nil
    }

    init?(typeIdentifier: String) {
        guard let type = UTType(typeIdentifier) else { return nil }
        if type.conforms(to: .heic) || type.identifier == "public.heif" {
            self = .heic
        } else if let format = ImageFormat.allCases.first(where: { type.conforms(to: $0.utType) }) {
            self = format
        } else {
            return nil
        }
    }

    /// Every type a user can drop in, for drag & drop and open panels.
    public static var readableTypes: [UTType] {
        allCases.map(\.utType) + [UTType("public.heif")].compactMap { $0 }
    }
}

/// What the user picked in the format selector.
public enum OutputTarget: Hashable, Codable, Sendable {
    /// Only compress, keeping each file's own format.
    case keepFormat
    case format(ImageFormat)

    public func resolved(for input: ImageFormat) -> ImageFormat {
        switch self {
        case .keepFormat: input
        case .format(let format): format
        }
    }
}
