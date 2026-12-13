import LicenseCore
import SwiftUI

extension CommercialSettingsSection {
    func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var statusTitle: String {
        if store.currentReleaseRequiresNewLicense {
            return L10n.string(
                "commercial.state.releaseLicenseRequired",
                "Diese Version benötigt eine neue Lizenz"
            )
        }
        switch store.installedReleaseAccess {
        case .invalidMetadata:
            return L10n.string(
                "commercial.state.releaseMetadataInvalid",
                "Release-Metadaten ungültig"
            )
        case .unrestricted, .authorized, .requiresEligibleReceipt:
            break
        }
        if store.usesV2Runtime {
            switch store.v2AccessState {
            case .noReceipt: return L10n.string("commercial.state.notStarted", "Trial noch nicht gestartet")
            case .trialActive: return L10n.string("commercial.state.trialActive", "Trial aktiv")
            case .trialExpired: return L10n.string("commercial.state.trialExpiredV2", "Trial abgelaufen · Nur Lesen und Export")
            case .trialDenied: return L10n.string("commercial.state.trialDeniedV2", "Trial auf diesem Mac nicht verfügbar")
            case .perpetualActive:
                return store.isManagedFullAccessActive
                    ? L10n.string("commercial.state.managedFullV2", "Vollzugang aktiv")
                    : L10n.string("commercial.state.perpetualV2", "Dauerlizenz aktiv")
            case .perpetualDenied(let reason): return deniedTitle(reason)
            }
        }
        switch store.state {
        case .trialNotStarted: return L10n.string("commercial.state.notStarted", "Trial noch nicht gestartet")
        case .trialActive: return L10n.string("commercial.state.trialActive", "Trial aktiv")
        case .grace: return L10n.string("commercial.state.legacyMigration", "Legacy-Lizenzstatus muss aktualisiert werden")
        case .expired: return L10n.string("commercial.state.expired", "Trial abgelaufen")
        case .licensed: return L10n.string("commercial.state.licensed", "Lizenz aktiv")
        case .deactivated: return L10n.string("commercial.state.deactivated", "Mac deaktiviert")
        case .refunded: return L10n.string("commercial.state.refunded", "Lizenz erstattet")
        case .revoked: return L10n.string("commercial.state.revoked", "Lizenz gesperrt")
        case .deviceLimitReached: return L10n.string("commercial.state.deviceLimit", "Geräte-Limit erreicht")
        case .clockInvalid: return L10n.string("commercial.state.clockInvalid", "Systemzeit nicht vertrauenswürdig")
        case .configurationInvalid: return L10n.string("commercial.state.configurationInvalid", "Build-Konfiguration ungültig")
        }
    }

    var statusDetail: String {
        if store.currentReleaseRequiresNewLicense {
            return L10n.string(
                "commercial.detail.releaseLicenseRequired",
                "Dieser Build liegt außerhalb des bisher freigegebenen Updatezeitraums. Vor einer neuen vollständigen Lizenz werden keine Einstellungen oder Daten migriert. Installiere alternativ deine letzte berechtigte Version."
            )
        }
        switch store.installedReleaseAccess {
        case .invalidMetadata:
            return L10n.string(
                "commercial.detail.releaseMetadataInvalid",
                "Der Direct-Build enthält keinen gültigen, signierten Veröffentlichungszeitpunkt. Datenzugriff und Migration bleiben vorsorglich gesperrt."
            )
        case .unrestricted, .authorized, .requiresEligibleReceipt:
            break
        }
        if store.usesV2Runtime {
            switch store.v2AccessState {
            case .noReceipt:
                return L10n.string("commercial.detail.notStarted", "Der Trial beginnt erst, wenn du ihn bewusst startest.")
            case .trialActive(let endsAt):
                return L10n.format("commercial.detail.trialActiveV2", "Alle Funktionen sind bis %@ verfügbar.", formatted(endsAt))
            case .trialExpired:
                return L10n.string("commercial.detail.trialExpiredV2", "Bestehende Projekte bleiben les- und exportierbar. Neue Aufnahmen, Bearbeitung, AI, Uploads und Freigaben benötigen eine Lizenz.")
            case .trialDenied:
                return L10n.string("commercial.detail.trialDeniedV2", "Der signierte Trial-Beleg wurde auf einen anderen Mac verschoben. Bestehende Daten bleiben les- und exportierbar.")
            case .perpetualActive:
                return store.isManagedFullAccessActive
                    ? L10n.string(
                        "commercial.detail.managedFullV2",
                        "Dieser Mac hat den signierten, serververwalteten Vollzugang. Alle Funktionen sind freigeschaltet; ein späterer Wechsel auf reguläre Lizenzen wird nur über einen signierten Online-Status wirksam."
                    )
                    : L10n.string("commercial.detail.perpetualV2", "Dieser Mac darf alle enthaltenen Funktionen dauerhaft nutzen; für Produktnutzung ist keine regelmäßige Onlineprüfung nötig.")
            case .perpetualDenied:
                return L10n.string("commercial.detail.perpetualDeniedV2", "Der beim freiwilligen Onlinekontakt erhaltene signierte Sperrbeleg lässt bestehende Daten les- und exportierbar.")
            }
        }
        switch store.state {
        case .trialNotStarted: return L10n.string("commercial.detail.notStarted", "Der Trial beginnt erst, wenn du ihn bewusst startest.")
        case .trialActive: return L10n.string("commercial.detail.trialActive", "Alle Funktionen sind während des Trials verfügbar.")
        case .grace: return L10n.string("commercial.detail.legacyMigration", "Dieser ältere lokale Lizenzstatus wird bei einer bewussten Aktualisierung in den Dauerbeleg überführt.")
        case .expired: return L10n.string("commercial.detail.expired", "Lokale Daten bleiben lesbar; produktive Aktionen benötigen eine Lizenz.")
        case .licensed: return L10n.string("commercial.detail.licensed", "Dieser Mac darf DisplayPilot verwenden.")
        case .deactivated: return L10n.string("commercial.detail.deactivated", "Dieser Mac wurde für die Lizenz deaktiviert.")
        case .refunded: return L10n.string("commercial.detail.refunded", "Lokale Daten bleiben erhalten; produktive Aktionen sind deaktiviert.")
        case .revoked: return L10n.string("commercial.detail.revoked", "Die Lizenz wurde serverseitig gesperrt.")
        case .deviceLimitReached: return L10n.string("commercial.detail.deviceLimit", "Deaktiviere einen anderen Mac und versuche die Aktivierung erneut.")
        case .clockInvalid: return L10n.string("commercial.detail.clockInvalid", "Produktive Aktionen bleiben gesperrt, bis ein neuer signierter Zeitnachweis vorliegt.")
        case .configurationInvalid: return L10n.string("commercial.detail.configurationInvalid", "Dieser Build enthält keine vollständige, vertrauenswürdige Distributionskonfiguration.")
        }
    }

    var statusSymbol: String {
        store.allowsProductActions ? "checkmark.seal.fill" : "lock.trianglebadge.exclamationmark.fill"
    }

    var statusColor: Color {
        store.allowsProductActions ? .green : .orange
    }

    func deniedTitle(_ reason: LicenseReceiptDenyReason) -> String {
        if reason == .refunded { return L10n.string("commercial.state.refunded", "Lizenz erstattet") }
        if reason == .deviceDeactivated { return L10n.string("commercial.state.deactivated", "Mac deaktiviert") }
        return L10n.string("commercial.state.revoked", "Lizenz gesperrt")
    }

    func updateEligibilityDetail(for release: CommercialV2ReleaseCatalog) -> String {
        guard release.publicationStatus == "published", let published = release.publishedAt else {
            return L10n.string("commercial.updates.withheldV2", "Der Katalogeintrag ist noch nicht als installierbarer Release veröffentlicht.")
        }
        if store.v2ReceiptSummary?.accessMode == .managedFull {
            return L10n.string(
                "commercial.updates.managedEligibleV2",
                "Dieser Release ist im verwalteten Vollzugang enthalten. Die App lädt ihn nur über eine kurzlebige, signierte Update-Sitzung."
            )
        }
        guard let eligibleUntil = store.v2ReceiptSummary?.updateEligibleUntil,
              let publishedAt = LicenseDate.parse(published)
        else {
            return L10n.string("commercial.updates.purchaseNeededV2", "Der Release ist sichtbar; eine aktive Dauerlizenz entscheidet über den geschützten Download.")
        }
        return publishedAt <= eligibleUntil
            ? L10n.string("commercial.updates.eligibleV2", "Dieser Release liegt innerhalb deines enthaltenen Updatezeitraums.")
            : L10n.string("commercial.updates.newLicenseV2", "Dieser Release liegt außerhalb deines Updatezeitraums. Die letzte berechtigte Version bleibt dauerhaft verfügbar; für diesen Release ist eine neue vollständige Lizenz nötig.")
    }

    func formatted(_ date: Date) -> String {
        date.formatted(date: .long, time: .shortened)
    }

    func renameBinding(for device: CommercialDevice) -> Binding<String> {
        Binding(
            get: { deviceRenameDrafts[device.id] ?? device.label },
            set: { deviceRenameDrafts[device.id] = $0 }
        )
    }

    func normalizedRename(for device: CommercialDevice) -> String {
        (deviceRenameDrafts[device.id] ?? device.label)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func renameIsValid(for device: CommercialDevice) -> Bool {
        let label = normalizedRename(for: device)
        return !label.isEmpty && label.count <= 80 && label != device.label
    }
}
