import Foundation

/// Why a file failed. The app turns each case into a localized message for its row.
public enum ConversionError: Error, Equatable, Sendable {
    case unsupportedInput
    case unreadable
    case encodingFailed(ImageFormat)
    case emptyPDF
    case writeFailed(String)
    case cancelled
}

/// Non-fatal things the user should know about a result.
public enum ConversionWarning: String, Hashable, Codable, Sendable {
    /// Transparent pixels were filled with white because the output format has no alpha.
    case transparencyFilled
    /// The requested PNG quality could not be reached with a palette, so the PNG is lossless.
    case pngKeptLossless
}
