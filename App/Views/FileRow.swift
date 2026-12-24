import GrosCore
import SwiftUI

struct FileRow: View {
    @ObservedObject var item: FileItem
    @EnvironmentObject private var model: BatchModel
    @EnvironmentObject private var settings: AppSettings
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                sizes
            }
            Spacer(minLength: 8)
            status
            if isHovered && !item.isActive {
                Button {
                    model.remove(item)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Quitar de la lista")
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if !item.outputs.isEmpty {
                Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting(item.outputs) }
            }
            Button("Mostrar original en Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Divider()
            Button("Quitar de la lista") { model.remove(item) }
                .disabled(item.isActive)
        }
    }

    private var thumbnail: some View {
        Group {
            if let image = item.thumbnail {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 40, height: 40)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.quaternary))
    }

    @ViewBuilder
    private var sizes: some View {
        HStack(spacing: 6) {
            Text(Formatting.bytes(item.originalBytes))
            switch item.state {
            case .done(_, let bytes?, _):
                Image(systemName: "arrow.right").font(.caption2)
                Text(Formatting.bytes(bytes)).foregroundStyle(.primary)
            case .done(_, nil, _):
                Image(systemName: "arrow.right").font(.caption2)
                Text("incluida en el PDF")
            case .needsDecision(let result):
                Image(systemName: "arrow.right").font(.caption2)
                Text(Formatting.bytes(result.outputByteCount)).foregroundStyle(.orange)
            case .pending:
                switch item.estimate {
                case .bytes(let estimate):
                    Image(systemName: "arrow.right").font(.caption2)
                    Text("≈ \(Formatting.bytes(estimate))").foregroundStyle(.primary)
                case .calculating:
                    Text("calculando…")
                case .unavailable:
                    Text("sin estimación")
                }
                if let format = item.format, settings.conversion.replacesOriginal(of: format) {
                    Text("· se sobrescribirá").foregroundStyle(.orange)
                }
            default:
                EmptyView()
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var status: some View {
        switch item.state {
        case .pending:
            HStack(spacing: 8) {
                Text("Sin procesar").font(.caption).foregroundStyle(.secondary)
                if case .bytes(let estimate) = item.estimate, item.originalBytes > 0 {
                    SavingsBadge(original: item.originalBytes, result: estimate, estimated: true)
                }
            }
        case .queued:
            Text("En cola").font(.caption).foregroundStyle(.secondary)
        case .processing(let fraction):
            ProgressRing(fraction: fraction)
        case .done(let outputs, let bytes, let warnings):
            HStack(spacing: 8) {
                if !warnings.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .help(warnings.map(\.message).sorted().joined(separator: "\n"))
                }
                Label(item.replacedOriginal ? String(localized: "Sobrescrito") : String(localized: "Guardado"),
                      systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                if let bytes, item.originalBytes > 0 {
                    SavingsBadge(original: item.originalBytes, result: bytes)
                }
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting(outputs)
                } label: {
                    Image(systemName: "magnifyingglass.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Mostrar en Finder")
            }
        case .needsDecision(let result):
            HStack(spacing: 6) {
                Text("Pesa más que el original")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button("Conservar original") { model.keepOriginal(item) }
                Button(result.replacesOriginal ? String(localized: "Sobrescribir igualmente")
                                               : String(localized: "Guardar igualmente")) { model.saveAnyway(item) }
            }
            .controlSize(.small)
        case .keptOriginal:
            Label("Se conservó el original", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failed(let error):
            Label(error.message, systemImage: "xmark.octagon.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
                .help(error.message)
        }
    }
}
