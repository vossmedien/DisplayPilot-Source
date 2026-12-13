import AppKit
import SwiftUI

struct DiagnosticsEventRow: View {
    let event: DiagnosticsEvent

    @State private var didCopy = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: event.level == "error" ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(event.level == "error" ? .red : .secondary)
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(event.source)
                        .font(.caption2.weight(.semibold))
                    if let occurredAt = event.occurredAt {
                        Text(occurredAt)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Text(event.message)
                    .font(.caption)
                    .foregroundStyle(event.level == "error" ? .red : .primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button {
                copyEvent()
            } label: {
                Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .foregroundStyle(didCopy ? .green : .secondary)
            .help(didCopy ? L10n.string("common.copied", "Kopiert") : L10n.string("common.copy", "Kopieren"))
            .accessibilityLabel(L10n.string("common.copy", "Kopieren"))
        }
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func copyEvent() {
        Task {
            do {
                try await ClipboardCopyCenter.shared.copyGeneratedText(
                    "[\(event.level)] \(event.source): \(event.message)",
                    title: L10n.string("diagnostics.event.copyTitle", "Diagnoseereignis")
                )
                didCopy = true
                try? await Task.sleep(for: .seconds(1.4))
                didCopy = false
            } catch {
                DisplayPilotLog.clipboard.error("Diagnostics event copy failed without content disclosure")
            }
        }
    }
}
