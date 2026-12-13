import SwiftUI

struct DiagnosticsSecuritySummaryView: View {
    let summary: DiagnosticsSecuritySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L10n.string("diagnostics.security.title", "Sicherheit"), systemImage: "checkmark.shield")
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                row(
                    L10n.string("diagnostics.security.clientKey", "webOS-Client-Key"),
                    summary.keychainClientKeyConfigured
                        ? L10n.string("diagnostics.security.keychainConfigured", "Im Schlüsselbund konfiguriert")
                        : L10n.string("diagnostics.security.notConfigured", "Nicht konfiguriert")
                )
                row(
                    L10n.string("diagnostics.security.certificate", "webOS-Zertifikat"),
                    trustTitle
                )
                row(
                    L10n.string("diagnostics.security.commands", "Befehlsaktionen"),
                    L10n.format(
                        "diagnostics.security.commandCount",
                        "%d konfiguriert, %d zu prüfen",
                        summary.structuredCommandActionCount,
                        summary.legacyCommandReviewCount
                    )
                )
                row(
                    L10n.string("diagnostics.security.sandbox", "App Sandbox"),
                    summary.appSandboxEnabled
                        ? L10n.string("common.on", "An")
                        : L10n.string("diagnostics.security.sandboxException", "Bewusste Ausnahme für Systemsteuerung")
                )
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }

    private var trustTitle: String {
        switch WebOSTrustBindingState(rawValue: summary.webOSTrustBindingState) {
        case .bound:
            L10n.string("input.lg.trust.bound", "Sicher gebunden")
        case .invalidHost:
            L10n.string("input.lg.trust.invalidHost", "Keine lokale Adresse")
        case .unavailable:
            L10n.string("input.lg.trust.unavailable", "Nicht verfügbar")
        case .unconfigured, .none:
            L10n.string("input.lg.trust.unconfigured", "Noch nicht gebunden")
        }
    }
}
