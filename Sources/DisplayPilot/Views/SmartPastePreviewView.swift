import SwiftUI

struct SmartPastePreviewView: View {
    @ObservedObject var coordinator: SmartPasteCoordinator

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            controls
            Divider()
            previewContent
            messages
            Divider()
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.2), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 28, y: 14)
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.badge.checkmark")
                .font(.title2.weight(.semibold))
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("smartPaste.preview.title", "Smart-Paste-Vorschau"))
                    .font(.headline)
                Text(targetDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if coordinator.isProcessing { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 18)
        .frame(height: 66)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Text(L10n.string("smartPaste.preview.transformation", "Transformation"))
                .font(.caption.weight(.semibold))
            Picker("", selection: Binding(
                get: { coordinator.selectedFormat },
                set: { coordinator.selectFormat($0) }
            )) {
                ForEach(coordinator.availableFormats) { format in
                    Text(format.localizedTitle).tag(format)
                }
            }
            .labelsHidden()
            .frame(width: 230)
            Spacer()
            if coordinator.selectedFormat.usesLocalModel {
                Label(
                    FoundationModelSmartPasteTransformer.isModelAvailable
                        ? L10n.string("smartPaste.preview.onDevice", "Nur auf diesem Mac")
                        : L10n.string("smartPaste.preview.modelUnavailable", "Lokales Modell nicht verfügbar"),
                    systemImage: "apple.intelligence"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 52)
    }

    private var previewContent: some View {
        HStack(spacing: 12) {
            textPanel(
                title: L10n.format(
                    "smartPaste.preview.source",
                    "Quelle · %@",
                    coordinator.preview?.sourceFormat ?? "—"
                ),
                text: coordinator.preview?.sourceText ?? ""
            )
            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            textPanel(
                title: L10n.format(
                    "smartPaste.preview.target",
                    "Ziel · %@",
                    coordinator.preview?.targetFormat ?? coordinator.selectedFormat.localizedTitle
                ),
                text: coordinator.preview?.outputText ?? ""
            )
        }
        .padding(16)
        .frame(maxHeight: .infinity)
    }

    private func textPanel(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                Text(text.isEmpty && coordinator.isProcessing
                     ? L10n.string("smartPaste.preview.processing", "Wird lokal verarbeitet …")
                     : text)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(10)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var messages: some View {
        if let preview = coordinator.preview, preview.containsLikelySecret {
            Label(
                L10n.string(
                    "smartPaste.preview.secret",
                    "Möglicher Secret-Inhalt erkannt. Modellfunktionen sind gesperrt; der Inhalt wird weder protokolliert noch temporär gespeichert."
                ),
                systemImage: "key.slash"
            )
            .font(.caption)
            .foregroundStyle(.orange)
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
        }
        if let preview = coordinator.preview, preview.requiresTerminalConfirmation {
            Toggle(
                L10n.string(
                    "smartPaste.preview.terminalConfirm",
                    "Mehrzeiligen Terminal-Inhalt bewusst einfügen; er kann Befehle enthalten"
                ),
                isOn: $coordinator.hasAcknowledgedTerminalRisk
            )
            .toggleStyle(.checkbox)
            .font(.caption)
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
        }
        if let error = coordinator.error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
                .accessibilityLabel(L10n.format("smartPaste.preview.error", "Fehler: %@", error))
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text(L10n.string(
                "smartPaste.preview.undo",
                "Abbrechen ändert nichts. Nach dem Einfügen wird das vorherige Pasteboard automatisch wiederhergestellt; ⌘Z wirkt in der Ziel-App."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            Spacer()
            Button(L10n.string("common.cancel", "Abbrechen")) { coordinator.cancel() }
                .keyboardShortcut(.cancelAction)
            Button(L10n.string("smartPaste.preview.paste", "Sicher einfügen")) { coordinator.commit() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(coordinator.isProcessing || coordinator.preview == nil ||
                    (coordinator.preview?.requiresTerminalConfirmation == true && !coordinator.hasAcknowledgedTerminalRisk))
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 58)
    }

    private var targetDescription: String {
        guard let preview = coordinator.preview else {
            return L10n.string("smartPaste.preview.inspecting", "Ziel und Fokus werden sicher geprüft …")
        }
        return L10n.format("smartPaste.preview.destination", "Ziel-App: %@", preview.targetApplication)
    }
}
