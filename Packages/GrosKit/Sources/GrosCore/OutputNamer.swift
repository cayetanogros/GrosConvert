import Darwin
import Foundation

/// Moves finished files next to the original without ever overwriting:
/// foto-min.webp, then foto-min-2.webp, foto-min-3.webp...
enum OutputNamer {
    static func commit(_ temporary: URL, to directory: URL, baseName: String, fileExtension: String) throws -> URL {
        var number = 1
        while number < 10_000 {
            let name = number == 1 ? "\(baseName).\(fileExtension)" : "\(baseName)-\(number).\(fileExtension)"
            let destination = directory.appendingPathComponent(name)
            // RENAME_EXCL makes "only if the name is free" atomic, so concurrent jobs cannot collide.
            if renamex_np(temporary.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
            switch errno {
            case EEXIST:
                number += 1
            case EXDEV:
                // Different volume: copy (copyItem refuses to overwrite) then remove the temp file.
                if FileManager.default.fileExists(atPath: destination.path) {
                    number += 1
                    continue
                }
                do {
                    try FileManager.default.copyItem(at: temporary, to: destination)
                    try? FileManager.default.removeItem(at: temporary)
                    return destination
                } catch {
                    if FileManager.default.fileExists(atPath: destination.path) { number += 1; continue }
                    throw ConversionError.writeFailed(directory.path)
                }
            default:
                throw ConversionError.writeFailed(directory.path)
            }
        }
        throw ConversionError.writeFailed(directory.path)
    }
}
