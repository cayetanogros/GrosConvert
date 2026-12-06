import Foundation
import GrosCore

enum Formatting {
    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    /// "-58 %" style change between two sizes.
    static func change(from original: Int64, to result: Int64) -> String {
        guard original > 0 else { return "" }
        let fraction = Double(result - original) / Double(original)
        return fraction.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always()))
    }
}

extension ConversionError {
    var message: String {
        switch self {
        case .unsupportedInput: String(localized: "Formato no admitido")
        case .unreadable: String(localized: "No se pudo leer el archivo")
        case .encodingFailed(let format): String(localized: "No se pudo crear el \(format.displayName)")
        case .emptyPDF: String(localized: "El PDF no tiene páginas")
        case .writeFailed: String(localized: "No se pudo guardar en la carpeta del original")
        case .cancelled: String(localized: "Cancelado")
        }
    }
}

extension ConversionWarning {
    var message: String {
        switch self {
        case .transparencyFilled: String(localized: "La transparencia se rellenó con blanco")
        case .pngKeptLossless: String(localized: "Guardado sin pérdida: con menos colores perdía demasiada calidad")
        }
    }
}

extension OutputTarget {
    var label: String {
        switch self {
        case .keepFormat: String(localized: "Mantener formato")
        case .format(let format): format.displayName
        }
    }

    static var allChoices: [OutputTarget] { [.keepFormat] + ImageFormat.allCases.map { .format($0) } }
}
