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
            FileDrop.urls(from: providers) { model.intake($0) }
            return true
        }
        .frame(minWidth: 620, minHeight: 420)
    }

    private func addFromPanel() {
        model.intake(FileDrop.chooseFiles())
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
                Text("Los archivos se procesan al soltarlos con el formato y la calidad de abajo. Las carpetas se muestran antes para que confirmes.")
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
        VStack(alignment: .leading, spacing: 10) {
            FormatPicker(target: $settings.target)
            HStack(alignment: .top, spacing: 16) {
                QualitySlider(value: $settings.sliderQuality, target: settings.target)
                    .frame(maxWidth: 320)
                Spacer(minLength: 8)
                EstimateSummary()
                    .padding(.top, 1)
            }
            HStack {
                Button {
                    model.intake(FileDrop.chooseFiles())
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
                    Text(model.pendingItems.isEmpty ? String(localized: "Procesar")
                                                    : String(localized: "Procesar \(model.pendingItems.count) archivos"))
                        .frame(minWidth: 80)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(model.pendingItems.isEmpty)
            }
            .labelStyle(.titleAndIcon)
        }
        .padding(16)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct EstimateSummary: View {
    @EnvironmentObject private var model: BatchModel

    var body: some View {
        let totals = model.pendingTotals
        VStack(alignment: .trailing, spacing: 3) {
            if totals.original > 0 {
                HStack(spacing: 6) {
                    Text(Formatting.bytes(totals.original))
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    if let estimated = totals.estimated {
                        Text("≈ \(Formatting.bytes(estimated))")
                            .fontWeight(.semibold)
                        SavingsBadge(original: totals.original, result: estimated, estimated: true)
                    } else {
                        Text("calculando…")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout.monospacedDigit())
                Text("Estimación para \(model.pendingItems.count) archivos pendientes")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
