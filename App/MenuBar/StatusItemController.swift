import AppKit
import Combine
import SwiftUI

/// Menu bar icon: click opens the mini panel, dropping files processes them with the last settings.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private var subscriptions: Set<AnyCancellable> = []

    init(model: BatchModel, settings: AppSettings, openWindow: @escaping () -> Void, openSettings: @escaping () -> Void) {
        super.init()
        popover.behavior = .transient
        popover.animates = true
        let closeAndRun: (@escaping () -> Void) -> () -> Void = { [weak popover] action in
            { popover?.performClose(nil); action() }
        }
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPanel(openWindow: closeAndRun(openWindow), openSettings: closeAndRun(openSettings))
                .environmentObject(model)
                .environmentObject(settings))

        guard let button = statusItem.button else { return }
        setIcon(processing: false)
        button.target = self
        button.action = #selector(togglePopover)
        button.toolTip = "GrosConvert"

        let dropView = StatusDropView(frame: button.bounds)
        dropView.autoresizingMask = [.width, .height]
        dropView.onDrop = { urls in
            if model.intake(urls) { openWindow() } // folders wait in the window for Process
        }
        dropView.onClick = { [weak self] in self?.togglePopover() }
        dropView.onHighlight = { [weak button] on in button?.highlight(on) }
        button.addSubview(dropView)

        model.$runningBatches
            .map { $0 > 0 }
            .removeDuplicates()
            .sink { [weak self] processing in self?.setIcon(processing: processing) }
            .store(in: &subscriptions)
    }

    private func setIcon(processing: Bool) {
        let name = processing ? "arrow.triangle.2.circlepath" : "rectangle.compress.vertical"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "GrosConvert")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

/// Transparent layer over the status bar button that accepts file drops and passes clicks through.
private final class StatusDropView: NSView {
    var onDrop: ([URL]) -> Void = { _ in }
    var onClick: () -> Void = {}
    var onHighlight: (Bool) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) { onClick() }
    override func rightMouseDown(with event: NSEvent) { onClick() }

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !fileURLs(sender).isEmpty else { return [] }
        onHighlight(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { onHighlight(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onHighlight(false)
        let urls = fileURLs(sender)
        guard !urls.isEmpty else { return false }
        onDrop(urls)
        return true
    }
}
