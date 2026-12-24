import AppKit
import GrosCore
import QuickLookThumbnailing

/// One row of the list: an input file and what happened to it.
@MainActor
final class FileItem: ObservableObject, Identifiable {
    enum State {
        case pending
        case queued
        case processing(Double)
        /// Saved. `bytes` is nil for images whose size is counted in a combined PDF's first row.
        case done(outputs: [URL], bytes: Int64?, warnings: Set<ConversionWarning>)
        /// Bigger than the original: waiting for "keep original" or "save anyway".
        case needsDecision(ConversionResult)
        case keptOriginal
        case failed(ConversionError)
    }

    enum Estimate: Equatable {
        case calculating
        case bytes(Int64)
        case unavailable
    }

    let id = UUID()
    let url: URL
    let originalBytes: Int64
    /// Nil when the file is not a supported image or PDF.
    let format: ImageFormat?
    /// Settings captured when the file came from the menu bar or a Quick Action.
    /// Nil means "use whatever the window shows when Process is pressed".
    let pinnedSettings: ConversionSettings?

    @Published var state: State = .pending
    @Published var estimate: Estimate = .calculating
    @Published var thumbnail: NSImage?

    init(url: URL, pinnedSettings: ConversionSettings? = nil) {
        self.url = url
        format = ImageFormat(contentsOf: url)
        self.pinnedSettings = pinnedSettings
        originalBytes = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    var name: String { url.lastPathComponent }

    var isPending: Bool {
        if case .pending = state { return true }
        return false
    }

    /// The finished file took the place of the original.
    var replacedOriginal: Bool { outputs.contains(url) }

    var isActive: Bool {
        switch state {
        case .queued, .processing: true
        default: false
        }
    }

    var outputs: [URL] {
        if case .done(let outputs, _, _) = state { return outputs }
        return []
    }

    func loadThumbnail() {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 44, height: 44),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                   representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let image = representation?.nsImage else { return }
            DispatchQueue.main.async { self?.thumbnail = image }
        }
    }
}
