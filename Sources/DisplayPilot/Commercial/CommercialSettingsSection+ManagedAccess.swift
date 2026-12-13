import LicenseCore
import SwiftUI

extension CommercialSettingsSection {
    var managedAccessCard: some View {
        settingsCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: L10n.string("commercial.managedFull.title", "Verwalteter Vollzugang"),
                    systemImage: "checkmark.seal"
                )
                Text(L10n.string(
                    "commercial.managedFull.detail",
                    "Für diese Ausgabe ist kein Lizenzschlüssel nötig. Alle veröffentlichten Updates sind enthalten, solange der verwaltete Vollzugang aktiv ist. Der signierte Status wird bei App-Start, Netzwiederkehr und in großen Abständen aktualisiert; Netzwerkfehler sperren die App nicht."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Label(
                        L10n.string("commercial.managedFull.fullFeatures", "Alle Funktionen freigeschaltet"),
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.green)
                    Spacer()
                    Button(L10n.string("commercial.refresh", "Status aktualisieren")) {
                        Task { await store.refreshEntitlement() }
                    }
                    .buttonStyle(.link)
                    .disabled(!store.allowsSessionNetworkRequests || store.isWorking)
                    .accessibilityIdentifier("commercial-managed-full-refresh")
                }
            }
        }
        .accessibilityIdentifier("commercial-managed-full-access")
    }

    @ViewBuilder
    func receiptSummary(_ summary: CommercialV2ReceiptSummary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let trialEndsAt = summary.trialEndsAt {
                Label(
                    L10n.format("commercial.receipt.trialEndV2", "Signiertes Trial-Ende: %@", formatted(trialEndsAt)),
                    systemImage: "calendar.badge.clock"
                )
                if case .trialActive = store.v2AccessState {
                    Button(L10n.string(
                        "commercial.hubTrialCode.create",
                        "Hub-Trial-Code erzeugen"
                    )) {
                        Task { await store.createHubTrialActivationCode() }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(!store.allowsSessionNetworkRequests || store.isWorking)
                    .accessibilityIdentifier("commercial-create-hub-trial-code")
                }
                if let hubCode = store.hubTrialActivationCode {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hubCode.code)
                            .font(.body.monospaced().weight(.semibold))
                            .textSelection(.enabled)
                            .accessibilityIdentifier("commercial-hub-trial-code")
                        if let expiresAt = LicenseDate.parse(hubCode.expiresAt) {
                            Text(L10n.format(
                                "commercial.hubTrialCode.expires",
                                "Nur einmal verwendbar · gültig bis %@",
                                formatted(expiresAt)
                            ))
                        }
                    }
                    .padding(8)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            if summary.accessMode == .managedFull {
                Label(
                    L10n.string(
                        "commercial.receipt.managedUpdatesV2",
                        "Alle Releases sind enthalten, solange der verwaltete Vollzugang aktiv ist."
                    ),
                    systemImage: "calendar.badge.checkmark"
                )
                Label(
                    L10n.string(
                        "commercial.receipt.managedFullV2",
                        "Eine spätere Sperrung wird beim nächsten erfolgreichen Onlinekontakt durch einen signierten Status wirksam."
                    ),
                    systemImage: "network.badge.shield.half.filled"
                )
            } else if let updateEligibleUntil = summary.updateEligibleUntil {
                Label(
                    L10n.format("commercial.receipt.updateEndV2", "Updates enthalten für Releases bis %@", formatted(updateEligibleUntil)),
                    systemImage: "calendar.badge.checkmark"
                )
                Label(
                    L10n.string("commercial.receipt.permanentV2", "Bereits berechtigte Versionen bleiben dauerhaft und vollständig offline nutzbar."),
                    systemImage: "checkmark.shield"
                )
            }
            Text(L10n.string(
                "commercial.receipt.replaceV2",
                "Eine neue vollständige Lizenz ersetzt nur den Beleg; Projekte, Einstellungen, Geräte- und Hub-Daten bleiben erhalten."
            ))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
