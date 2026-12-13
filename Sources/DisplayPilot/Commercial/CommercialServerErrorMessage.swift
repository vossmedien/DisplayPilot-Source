import Foundation

enum CommercialServerErrorMessage {
    static func description(for code: String) -> String {
        switch code {
        case "perpetual_receipt_required", "mac_update_receipt_required":
            L10n.string(
                "commercial.error.perpetualReceiptRequired",
                "Automatische Updates stehen nach Aktivierung einer Vollversion zur Verfügung. Der aktive Trial bleibt davon unberührt."
            )
        case "release_withheld", "release_not_publishable":
            L10n.string(
                "commercial.error.releaseWithheld",
                "Der aktuelle Release ist noch nicht zur Aktualisierung veröffentlicht."
            )
        case "release_outside_update_window":
            L10n.string(
                "commercial.error.releaseOutsideUpdateWindow",
                "Dieser Release liegt außerhalb des enthaltenen Updatezeitraums und benötigt eine neue vollständige Lizenz."
            )
        case "device_limit_reached":
            L10n.string(
                "commercial.error.deviceLimitReached",
                "Drei Macs sind bereits aktiv. Deaktiviere zuerst ein anderes Gerät."
            )
        case "hub_limit_reached", "hub_binding_in_use":
            L10n.string(
                "commercial.error.hubLimitReached",
                "Für diese Lizenz ist bereits ein anderer Video Hub aktiv. Deaktiviere ihn zuerst."
            )
        case "license_not_found":
            L10n.string(
                "commercial.error.licenseNotFound",
                "Der Lizenzschlüssel wurde nicht gefunden."
            )
        case "license_revoked", "product_access_revoked", "receipt_denied":
            L10n.string(
                "commercial.error.licenseRevoked",
                "Der signierte Lizenzstatus erlaubt diese Aktion nicht mehr."
            )
        case "trial_expired":
            L10n.string(
                "commercial.error.trialExpired",
                "Der 14-Tage-Trial ist abgelaufen. Bestehende Daten bleiben les- und exportierbar."
            )
        case "trial_identity_conflict", "trial_moved":
            L10n.string(
                "commercial.error.trialBindingConflict",
                "Dieser Trial ist bereits mit einer anderen Installation verbunden."
            )
        case "rate_limit_exceeded":
            L10n.string(
                "commercial.error.rateLimitExceeded",
                "Zu viele Anfragen. Bitte warte kurz und versuche es erneut."
            )
        case "device_deactivated":
            L10n.string(
                "commercial.error.deviceDeactivated",
                "Dieser Mac wurde für die Lizenz deaktiviert. Bestehende Daten bleiben les- und exportierbar."
            )
        case "binding_mismatch", "receipt_no_longer_active", "entitlement_no_longer_active":
            L10n.string(
                "commercial.error.receiptNoLongerActive",
                "Der lokale Beleg gehört nicht mehr zu dieser aktiven Installation. Aktualisiere den Lizenzstatus."
            )
        case "invalid_request":
            L10n.string(
                "commercial.error.invalidRequest",
                "Die Eingaben konnten nicht verarbeitet werden. Bitte prüfe sie und versuche es erneut."
            )
        default:
            L10n.string(
                "commercial.error.requestRejected",
                "Der Commercial-Service hat die Anfrage abgelehnt."
            )
        }
    }
}
