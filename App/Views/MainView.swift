import GrosCore
import SwiftUI

struct MainView: View {
    @EnvironmentObject private var model: BatchModel
    @EnvironmentObject private var settings: AppSettings
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if model.items.isEmpty {
                    DropZone(isTargeted: isTargeted) { addFromPanel() }
                } else {
                    FileList()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            ControlsBar()
        }
        .background(VisualEffectBackground())
        .overlay {
            if isTargeted && !model.items.isEmpty {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            FileDrop.urls(from: providers) { model.add($0) }
            return true
        }
        .frame(minWidth: 700, minHeight: 600)
    }

    private func addFromPanel() {
        model.add(FileDrop.chooseFiles())
    }
}

/// Empty state: the whole window is a drop target.
private struct DropZone: View {
    let isTargeted: Bool
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 44, weight: .light))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
            VStack(spacing: 4) {
                Text("Suelta tus imágenes aquí")
                    .font(.title3.weight(.semibold))
                Text("Verás cuánto se reduce cada archivo antes de guardar nada. Se procesan cuando pulses el botón.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Elegir archivos…", action: choose)
                .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.35))
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(isTargeted ? 0.08 : 0)))
                .padding(.horizontal, 20)
                .padding(.top, 36)
                .padding(.bottom, 16)
        }
        .scaleEffect(isTargeted ? 1.01 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isTargeted)
    }
}

private struct FileList: View {
    @EnvironmentObject private var model: BatchModel

    var body: some View {
        List {
            ForEach(model.items) { item in
                FileRow(item: item)
                    .listRowSeparator(.visible)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .padding(.top, 28) // clear the transparent title bar
    }
}

/// Format, quality, live estimate and the Process button.
private struct ControlsBar: View {
    @EnvironmentObject private var model: BatchModel
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(spacing: 12) {
            FormatPicker(target: $settings.target)
                .fixedSize()
            QualitySlider(value: $settings.sliderQuality, target: settings.target, alignment: .center)
                .frame(maxWidth: 400)
            EstimateSummary()
            DestinationControls()
            HStack {
                Button {
                    model.add(FileDrop.chooseFiles())
                } label: {
                    Label("Añadir", systemImage: "plus")
                }
                Button {
                    model.clear()
                } label: {
                    Label("Vaciar lista", systemImage: "trash")
                }
                .disabled(model.items.isEmpty)
                Spacer()
                if model.isProcessing {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.trailing, 4)
                }
                Button {
                    model.processPending()
                } label: {
                    Text(processTitle)
                        .frame(minWidth: 80)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(model.pendingReplacements.isEmpty ? .defaultAction : nil) // no accidental overwrites with Return
                .disabled(model.pendingItems.isEmpty)
            }
            .labelStyle(.titleAndIcon)
        }
        .padding(16)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var processTitle: String {
        let pending = model.pendingItems.count
        if pending == 0 { return String(localized: "Procesar") }
        return model.pendingReplacements.count == pending
            ? String(localized: "Sobrescribir \(pending) archivos")
            : String(localized: "Procesar \(pending) archivos")
    }
}

/// Where results go. Three visible choices, because it decides what happens to the originals.
private struct DestinationControls: View {
    @EnvironmentObject private var model: BatchModel
    @EnvironmentObject private var settings: AppSettings
    /// Last chosen folder, so switching between options does not lose it.
    @State private var lastFolder: URL?

    var body: some View {
        let overwrites = settings.conversion.overwritesOriginal
        let folder = settings.conversion.outputFolder
        VStack(spacing: 8) {
            Text("¿Dónde se guarda el resultado?")
                .font(.headline)
            HStack(spacing: 10) {
                DestinationCard(title: String(localized: "Junto al original"),
                                detail: String(localized: "Crea una copia nueva"),
                                symbol: "plus.square.on.square",
                                isSelected: !overwrites && folder == nil) { select(folder: nil) }
                DestinationCard(title: String(localized: "Sobrescribir"),
                                detail: String(localized: "Sustituye el original"),
                                symbol: "arrow.triangle.2.circlepath",
                                tint: .orange,
                                isSelected: overwrites) { select(folder: nil, overwrites: true) }
                DestinationCard(title: String(localized: "En otra carpeta"),
                                detail: folderDetail,
                                symbol: "folder",
                                isSelected: !overwrites && folder != nil,
                                action: selectFolder)
                    .help((folder ?? lastFolder)?.path ?? "")
            }
            if overwrites {
                Label(explanation, systemImage: model.pendingReplacements.isEmpty ? "info.circle" : "exclamationmark.triangle.fill")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(model.pendingReplacements.isEmpty ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { lastFolder = settings.conversion.outputFolder }
    }

    private var folderDetail: String {
        if let folder = settings.conversion.outputFolder {
            return String(localized: "\(folder.lastPathComponent) · Cambiar…")
        }
        return lastFolder?.lastPathComponent ?? String(localized: "Elegir carpeta…")
    }

    /// First click uses the last folder, if any; clicking again changes it.
    private func selectFolder() {
        if settings.conversion.outputFolder == nil, let lastFolder {
            select(folder: lastFolder)
        } else if let folder = FileDrop.chooseOutputFolder() {
            lastFolder = folder
            select(folder: folder)
        }
    }

    private func select(folder: URL?, overwrites: Bool = false) {
        settings.conversion.outputFolder = folder
        settings.conversion.overwritesOriginal = overwrites
    }

    private var replacesEverything: Bool {
        let pending = model.pendingItems.count
        return pending > 0 && model.pendingReplacements.count == pending
    }

    private var explanation: String {
        let replaced = model.pendingReplacements
        if model.pendingItems.isEmpty {
            return String(localized: "Los archivos que mantienen su formato se sustituyen por la versión comprimida.")
        }
        if replaced.isEmpty {
            return String(localized: "No se sobrescribe nada: al cambiar de formato se crea un archivo nuevo junto al original.")
        }
        var parts = [String(localized: "Los originales se sustituyen y no se puede deshacer.")]
        if !replacesEverything {
            parts.append(String(localized: "Los que cambian de formato se guardan aparte, junto al original."))
        }
        if replaced.contains(where: { $0.format == .pdf }) {
            parts.append(String(localized: "Los PDF pierden enlaces, anotaciones y formularios."))
        }
        return parts.joined(separator: " ")
    }
}

/// One option of a single-choice group: icon, title and what it does.
private struct DestinationCard: View {
    let title: String
    let detail: String
    let symbol: String
    var tint: Color = .accentColor
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(isSelected ? tint : .secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .fontWeight(.semibold)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? tint : Color.secondary.opacity(0.5))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(shape.fill(isSelected ? tint.opacity(0.16) : Color.primary.opacity(isHovered ? 0.09 : 0.05)))
            .overlay(shape.strokeBorder(isSelected ? tint : Color.primary.opacity(0.12), lineWidth: isSelected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }
}

/// What Process will achieve or, once nothing is waiting, what it achieved.
private struct EstimateSummary: View {
    @EnvironmentObject private var model: BatchModel

    var body: some View {
        VStack(spacing: 3) {
            if !model.pendingItems.isEmpty {
                switch model.pendingTotals {
                case .calculating:
                    Text("Calculando reducción…").foregroundStyle(.secondary)
                case .unavailable:
                    Text("Sin estimación").foregroundStyle(.secondary)
                case .estimated(let original, let result, let files):
                    sizes(original: original, result: result, estimated: true)
                    caption(Text("Estimación para \(files) archivos sin procesar"))
                }
            } else if !model.isProcessing {
                let summary = BatchSummary(model.items)
                if summary.processed > 0 {
                    sizes(original: summary.originalBytes, result: summary.outputBytes, estimated: false)
                    caption(Text("\(summary.processed) archivos guardados"))
                }
            }
        }
    }

    private func sizes(original: Int64, result: Int64, estimated: Bool) -> some View {
        HStack(spacing: 6) {
            Text(Formatting.bytes(original))
                .foregroundStyle(.secondary)
            Image(systemName: "arrow.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Text((estimated ? "≈ " : "") + Formatting.bytes(result))
                .fontWeight(.semibold)
            SavingsBadge(original: original, result: result, estimated: estimated)
        }
        .font(.title3.monospacedDigit())
    }

    private func caption(_ text: Text) -> some View {
        text.font(.caption).foregroundStyle(.secondary)
    }
}
