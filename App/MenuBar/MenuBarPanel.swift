import GrosCore
import SwiftUI

/// The popover under the menu bar icon.
struct MenuBarPanel: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var model: BatchModel
    let openWindow: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("GrosConvert")
                    .font(.headline)
                Spacer()
                if model.isProcessing {
                    ProgressView().controlSize(.small)
                }
            }
            FormatPicker(target: $settings.target, style: .menu)
            QualitySlider(value: $settings.sliderQuality, target: settings.target)
            Label("Suelta archivos sobre el icono de la barra de menús para procesarlos al momento con estos ajustes. Se guarda una copia junto al original.",
                  systemImage: "arrow.down.to.line")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                PanelButton(title: String(localized: "Abrir ventana principal"), symbol: "macwindow", action: openWindow)
                PanelButton(title: String(localized: "Ajustes…"), symbol: "gearshape", action: openSettings)
                PanelButton(title: String(localized: "Salir de GrosConvert"), symbol: "power") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}

private struct PanelButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(isHovered ? Color.primary.opacity(0.08) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
