import AppKit
@preconcurrency import UserNotifications

/// End-of-batch system notification with the total saving and a "Show in Finder" action.
@MainActor
enum Notifier {
    static let category = "batchFinished"
    static let showInFinderAction = "showInFinder"
    static let outputsKey = "outputs"
    static let undecidedKey = "undecided"

    static func setUp(delegate: UNUserNotificationCenterDelegate) {
        let center = UNUserNotificationCenter.current()
        center.delegate = delegate
        let show = UNNotificationAction(identifier: showInFinderAction,
                                        title: String(localized: "Mostrar en Finder"), options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: category, actions: [show],
                                                                 intentIdentifiers: [])])
    }

    static func postSummary(_ summary: BatchSummary) {
        guard summary.processed + summary.failed + summary.undecided > 0 else { return }
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = category
        content.title = title(for: summary)
        content.body = body(for: summary)
        content.userInfo = [outputsKey: summary.outputs.map(\.path), undecidedKey: summary.undecided > 0]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            center.add(request)
        }
    }

    private static func title(for summary: BatchSummary) -> String {
        let total = summary.processed + summary.failed + summary.undecided
        if summary.processed == total {
            return String(localized: "\(summary.processed) archivos listos")
        }
        return String(localized: "\(summary.processed) de \(total) archivos listos")
    }

    private static func body(for summary: BatchSummary) -> String {
        var parts: [String] = []
        if summary.processed > 0 {
            if summary.savedBytes > 0 {
                parts.append(String(localized: "Ahorro: \(Formatting.bytes(summary.savedBytes)) (\(Formatting.change(from: summary.originalBytes, to: summary.outputBytes)))"))
            } else {
                parts.append(String(localized: "Sin ahorro de espacio"))
            }
        }
        if summary.undecided > 0 {
            parts.append(String(localized: "\(summary.undecided) pesan más que el original: elige en la ventana"))
        }
        if summary.failed > 0 {
            parts.append(String(localized: "\(summary.failed) con error"))
        }
        return parts.joined(separator: " · ")
    }

    /// Reveals the outputs, or opens the window when files are waiting for a decision.
    static func handle(_ response: UNNotificationResponse, openWindow: () -> Void) {
        let info = response.notification.request.content.userInfo
        let outputs = (info[outputsKey] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        if response.actionIdentifier == showInFinderAction, !outputs.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(outputs)
        } else if (info[undecidedKey] as? Bool) == true || outputs.isEmpty {
            openWindow()
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(outputs)
        }
    }
}
