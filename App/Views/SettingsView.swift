import GrosCore
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            QualitySettings()
                .tabItem { Label("Calidad", systemImage: "slider.horizontal.3") }
        }
        .frame(width: 460)
    }
}

struct GeneralSettings: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                TextField("Sufijo", text: $settings.conversion.suffix, prompt: Text(ConversionSettings.defaultSuffix))
                Text("foto.jpg se guarda como foto\(settings.conversion.suffix).webp. Si ya existe, se numera. El original solo se sobrescribe si lo activas en la ventana principal.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Formato por defecto", selection: $settings.defaultTarget) {
                    ForEach(OutputTarget.allChoices, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Section {
                Toggle("Ocultar el icono del Dock", isOn: $settings.hideDockIcon)
                Text("GrosConvert seguirá disponible en la barra de menús.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Abrir al iniciar sesión", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { enabled in
                        do {
                            try LoginItem.set(enabled)
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = LoginItem.isEnabled
                        }
                    }
                if LoginItem.needsApproval {
                    Button("Aprobar en Ajustes del Sistema…") { LoginItem.openSystemSettings() }
                }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Acciones rápidas de Finder") {
                Text("Clic derecho sobre imágenes > Acciones rápidas: Comprimir y Convertir a WebP, JPG o PNG. Usan la última calidad guardada.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Activar o desactivar en Ajustes del Sistema…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences")!)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = LoginItem.isEnabled }
    }
}

struct QualitySettings: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section {
                row(String(localized: "Solo comprimir"), value: $settings.conversion.keepFormatQuality)
                ForEach(ImageFormat.allCases) { format in
                    row(format.displayName, value: binding(for: format))
                }
            } footer: {
                Text("Es la calidad con la que empieza cada formato. El slider de la ventana y de la barra de menús la actualiza, y las Acciones rápidas usan el último valor.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Restablecer valores recomendados") { settings.resetQualities() }
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ title: String, value: Binding<Int>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                       in: 0...100)
                    .controlSize(.small)
                Text("\(value.wrappedValue)")
                    .font(.body.monospacedDigit())
                    .frame(width: 28, alignment: .trailing)
            }
            .frame(width: 220)
        }
    }

    private func binding(for format: ImageFormat) -> Binding<Int> {
        Binding(
            get: { settings.conversion.qualities[format] ?? format.recommendedQuality },
            set: { settings.conversion.qualities[format] = min(100, max(0, $0)) }
        )
    }
}
