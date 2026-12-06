import AppKit
import UniformTypeIdentifiers

/// Finder Quick Action (UI-less Action extension). Extensions must be sandboxed, so this one
/// does no image work and needs no access to the files: it forwards their paths to the main
/// app (not sandboxed) through the grosconvert:// URL scheme, and the app processes them next
/// to the originals with its last saved settings.
///
/// The four Quick Action targets share this file; each one's Info.plist sets `GCAction`
/// (compress, webp, jpeg or png).
final class ActionRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let action = Bundle.main.object(forInfoDictionaryKey: "GCAction") as? String ?? "compress"
        let providers = (context.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let group = DispatchGroup()
        let lock = NSLock()
        var paths: [(Int, String)] = []

        for (index, provider) in providers.enumerated() where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                guard let url, url.isFileURL else { return }
                lock.lock()
                paths.append((index, url.path))
                lock.unlock()
            }
        }

        group.notify(queue: .main) {
            var components = URLComponents()
            components.scheme = "grosconvert"
            components.host = "process"
            components.queryItems = [URLQueryItem(name: "action", value: action)]
                + paths.sorted { $0.0 < $1.0 }.map { URLQueryItem(name: "path", value: $0.1) }
            if !paths.isEmpty, let url = components.url {
                NSWorkspace.shared.open(url)
            }
            context.completeRequest(returningItems: nil)
        }
    }
}
