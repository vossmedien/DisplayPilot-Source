import AppKit
import SwiftUI

enum StatusMessageStyle {
    case info
    case warning
    case error

    var systemImage: String {
        switch self {
        case .info:
            "info.circle"
        case .warning:
            "exclamationmark.triangle"
        case .error:
            "exclamationmark.triangle.fill"
        }
    }

    var foregroundColor: Color {
        switch self {
        case .info:
            .secondary
        case .warning:
            .orange
        case .error:
            .red
        }
    }

    var strokeColor: Color {
        switch self {
        case .info:
            .primary.opacity(0.10)
        case .warning:
            .orange.opacity(0.28)
        case .error:
            .red.opacity(0.28)
        }
    }
}

struct StatusMessageView: View {
    @Environment(\.featureCenterTextSize) private var textSize
    let message: String
    let style: StatusMessageStyle
    var showsCopyButton = true

    @State private var didCopy = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: style.systemImage)
                .featureCenterFont(size: 12, weight: .semibold)
                .foregroundStyle(style.foregroundColor)
                .frame(width: 16 * textSize.scale)

            Text(message)
                .featureCenterFont(.caption)
                .foregroundStyle(style.foregroundColor)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if showsCopyButton {
                Button {
                    copyMessage()
                } label: {
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .featureCenterFont(size: 11, weight: .semibold)
                        .frame(width: 20 * textSize.scale, height: 20 * textSize.scale)
                }
                .buttonStyle(.plain)
                .foregroundStyle(didCopy ? .green : .secondary)
                .help(didCopy
                    ? L10n.string("common.copied", "Kopiert")
                    : L10n.string("common.copy", "Kopieren")
                )
                .accessibilityLabel(L10n.string("common.copy", "Kopieren"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(style.strokeColor, lineWidth: 1)
        }
    }

    private func copyMessage() {
        Task {
            do {
                try await ClipboardCopyCenter.shared.copyGeneratedText(
                    message,
                    title: L10n.string("common.statusMessage", "Statusmeldung")
                )
                didCopy = true
                try? await Task.sleep(for: .seconds(1.4))
                didCopy = false
            } catch {
                DisplayPilotLog.clipboard.error("Status copy failed without content disclosure")
            }
        }
    }
}
