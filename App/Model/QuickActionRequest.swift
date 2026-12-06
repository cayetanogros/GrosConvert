import Foundation
import GrosCore

/// A request from a Finder Quick Action, delivered as
/// grosconvert://process?action=webp&path=/Users/.../foto.jpg&path=...
///
/// Trust boundary: any app or web page can open this URL scheme. The handler only ever
/// creates new files next to existing images (it never overwrites, moves or deletes), and
/// it accepts only absolute paths to existing regular files, capped in number.
struct QuickActionRequest {
    enum Action: String {
        case compress, webp, jpeg, png

        var target: OutputTarget {
            switch self {
            case .compress: .keepFormat
            case .webp: .format(.webp)
            case .jpeg: .format(.jpeg)
            case .png: .format(.png)
            }
        }
    }

    static let scheme = "grosconvert"
    static let maxFiles = 1_000

    let action: Action
    let files: [URL]

    init?(url: URL) {
        guard url.scheme == Self.scheme, url.host == "process",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let action = items.first(where: { $0.name == "action" })?.value.flatMap(Action.init(rawValue:)) else {
            return nil
        }
        let files = items.filter { $0.name == "path" }.compactMap(\.value).prefix(Self.maxFiles).compactMap { path -> URL? in
            guard path.hasPrefix("/") else { return nil }
            let url = URL(fileURLWithPath: path).standardizedFileURL
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            return values?.isRegularFile == true ? url : nil
        }
        guard !files.isEmpty else { return nil }
        self.action = action
        self.files = files
    }
}
