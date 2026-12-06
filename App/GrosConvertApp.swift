import SwiftUI

@main
struct GrosConvertApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Windows are managed by AppDelegate so the app can live only in the menu bar
        // and stay hidden when launched by a Quick Action. This scene only provides the menus.
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Ajustes…") { appDelegate.showSettings() }
                    .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("Abrir…") { appDelegate.openFiles() }
                    .keyboardShortcut("o")
            }
            CommandGroup(before: .windowList) {
                Button("Ventana principal") { appDelegate.showMainWindow() }
                    .keyboardShortcut("0")
                Divider()
            }
        }
    }
}
