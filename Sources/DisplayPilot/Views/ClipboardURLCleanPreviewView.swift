import SwiftUI

struct ClipboardURLCleanPreviewView: View {
    @ObservedObject var coordinator: ClipboardURLCleanCoordinator

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            previewContent
            status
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
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "link.badge.plus")
                .font(.title2.weight(.semibold))
                .accessibilityIdentifier("clipboard-clean-url-preview")
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("clipboard.cleanURL.title", "Clean URL"))
                    .font(.headline)
                Text(L10n.string(
                    "clipboard.cleanURL.subtitle",
                    "Tracking entfernen, Linkfunktion bewahren – vollständig lokal"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if coordinator.isApplying { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 18)
        .frame(height: 66)
    }

    private var previewContent: some View {
        HStack(spacing: 12) {
            urlPanel(
                title: L10n.string("clipboard.cleanURL.original", "Original"),
                text: coordinator.preview?.result.original ?? ""
            )
            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            urlPanel(
                title: L10n.string("clipboard.cleanURL.cleaned", "Bereinigt"),
                text: coordinator.preview?.result.cleaned ?? ""
            )
        }
        .padding(16)
        .frame(maxHeight: .infinity)
    }

    private func urlPanel(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                Text(text)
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
    private var status: some View {
        if let names = coordinator.preview?.result.removedParameterNames, !names.isEmpty {
            Label(
                L10n.format(
                    "clipboard.cleanURL.removed",
                    "Entfernt: %@",
                    names.joined(separator: ", ")
                ),
                systemImage: "checkmark.shield"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
        }
        if let message = coordinator.message {
            Label(message, systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
        }
        if let error = coordinator.error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text(L10n.string(
                "clipboard.cleanURL.privacy",
                "Keine Netzwerkabfrage. Signierte und sensible Links bleiben unangetastet."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            Spacer()
            if coordinator.canUndo {
                Button(L10n.string("common.undo", "Rückgängig")) { coordinator.undo() }
                    .accessibilityIdentifier("clipboard-clean-url-undo")
            }
            Button(L10n.string("common.cancel", "Abbrechen")) { coordinator.cancel() }
                .keyboardShortcut(.cancelAction)
            Button(L10n.string("clipboard.cleanURL.copy", "Bereinigte URL kopieren")) {
                coordinator.applyCleanedURL()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(coordinator.isApplying || coordinator.preview?.result.didChange != true)
            .accessibilityIdentifier("clipboard-clean-url-apply")
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 58)
    }
}
