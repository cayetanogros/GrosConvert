import Darwin
import Foundation

/// Moves finished files to their folder. `commit` never overwrites:
/// foto-min.webp, then foto-min-2.webp, foto-min-3.webp...
enum OutputNamer {
    /// Swaps the original for the finished file. On failure the original stays as it was.
    /// Keeps the original's name, permissions, creation date and Finder tags.
    static func replace(_ original: URL, with temporary: URL) throws -> URL {
        let destination = original.resolvingSymlinksInPath()
        // A rename only needs a writable folder, so read-only files must be checked explicitly.
        guard FileManager.default.isWritableFile(atPath: destination.path) else {
            throw ConversionError.writeFailed(destination.path)
        }
        do {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } catch {
            throw ConversionError.writeFailed(destination.path)
        }
        return original
    }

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
