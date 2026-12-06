import AppKit
import GrosCore
import SwiftUI
@preconcurrency import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let settings = AppSettings.shared
    let model = BatchModel.shared
    private var statusItem: StatusItemController?
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?

    func applicationWillFinishLaunching(_ notification: Notification) {
        settings.applyActivationPolicy()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Notifier.setUp(delegate: self)
        statusItem = StatusItemController(model: model, settings: settings,
                                          openWindow: { [weak self] in self?.showMainWindow() },
                                          openSettings: { [weak self] in self?.showSettings() })
        // Opened normally: show the window. Opened by a Quick Action, by files or at login: stay quiet.
        let isDefaultLaunch = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true
        if isDefaultLaunch && !LoginItem.launchedAtLogin {
            showMainWindow()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        var files: [URL] = []
        for url in urls {
            if let request = QuickActionRequest(url: url) {
                model.processNow(request.files, target: request.action.target)
            } else if url.isFileURL {
                files.append(url)
            }
        }
        // Files dropped on the Dock icon or opened with "Open With": add them and let the user choose.
        if !files.isEmpty {
            model.add(files)
            showMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: - Windows

    func showMainWindow() {
        if mainWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "GrosConvert"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(
                rootView: MainView().environmentObject(model).environmentObject(settings))
            window.setContentSize(NSSize(width: 760, height: 540))
            window.center()
            window.setFrameAutosaveName("MainWindow")
            mainWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: SettingsView().environmentObject(settings)))
            window.title = String(localized: "Ajustes de GrosConvert")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func openFiles() {
        let urls = FileDrop.chooseFiles()
        guard !urls.isEmpty else { return }
        model.add(urls)
        showMainWindow()
    }

    // MARK: - Notifications

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                Notifier.handle(response) { [weak self] in self?.showMainWindow() }
            }
            completionHandler()
        }
    }
}
