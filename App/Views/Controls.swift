import AppKit
import GrosCore
import SwiftUI

/// Window background that lets the desktop tint through, like Finder's sidebar.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

/// The single quality control, 0-100, with a short hint about what it means for the format.
struct QualitySlider: View {
    @Binding var value: Int
    let target: OutputTarget
    var showsHint = true
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 4) {
            HStack(spacing: 10) {
                Text("Calidad")
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }), in: 0...100)
                    .controlSize(.small)
                    .accessibilityValue(Text("\(value)"))
                Text("\(value)")
                    .font(.body.monospacedDigit())
                    .frame(width: 28, alignment: .trailing)
            }
            if showsHint, let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var hint: String? {
        switch target {
        case .format(.png):
            String(localized: "PNG: 100 es sin pérdida. Por debajo se reduce la paleta de colores.")
        case .keepFormat:
            String(localized: "Cada archivo conserva su formato y solo se comprime.")
        case .format(.pdf):
            String(localized: "Varias imágenes se unen en un PDF, una página por imagen.")
        default:
            nil
        }
    }
}

/// Segmented "Keep | JPG | PNG | WebP | HEIC | AVIF | PDF".
struct FormatPicker: View {
    @Binding var target: OutputTarget
    var style: Style = .segmented

    enum Style { case segmented, menu }

    var body: some View {
        switch style {
        case .segmented:
            Picker("Formato", selection: $target) { choices }
                .pickerStyle(.segmented)
                .labelsHidden()
        case .menu:
            Picker("Formato", selection: $target) { choices }
                .pickerStyle(.menu)
        }
    }

    private var choices: some View {
        ForEach(OutputTarget.allChoices, id: \.self) { choice in
            Text(choice == .keepFormat ? String(localized: "Igual") : choice.label)
                .help(choice.label)
                .tag(choice)
        }
    }
}

/// Small determinate ring for per-file progress.
struct ProgressRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: max(0.04, fraction))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: fraction)
        }
        .frame(width: 16, height: 16)
        .accessibilityLabel(Text("Procesando"))
        .accessibilityValue(Text(fraction.formatted(.percent.precision(.fractionLength(0)))))
    }
}

/// Green pill with the size change, or orange when it grew.
struct SavingsBadge: View {
    let original: Int64
    let result: Int64
    var estimated = false

    var body: some View {
        Text((estimated ? "≈ " : "") + Formatting.change(from: original, to: result))
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(result <= original ? Color.green : Color.orange)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill((result <= original ? Color.green : Color.orange).opacity(0.14)))
    }
}

enum FileDrop {
    /// Reads file URLs from drag providers.
    static func urls(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [(Int, URL)] = []
        for (index, provider) in providers.enumerated() {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL {
                    lock.lock()
                    urls.append((index, url))
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let ordered = urls.sorted { $0.0 < $1.0 }.map(\.1)
            MainActor.assumeIsolated { completion(ordered) }
        }
    }

    @MainActor
    static func chooseOutputFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Guardar aquí")
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    static func chooseFiles() -> [URL] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = ImageFormat.readableTypes
        panel.prompt = String(localized: "Añadir")
        return panel.runModal() == .OK ? panel.urls : []
    }
}
