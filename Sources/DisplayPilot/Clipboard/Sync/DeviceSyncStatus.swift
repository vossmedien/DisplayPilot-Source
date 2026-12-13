import Foundation

enum DeviceSyncAvailability: Equatable, Sendable {
    case checking
    case ready
    case relayNotConfigured
    case invalidEndpoint
    case trialOrLicenseRequired
    case licenseExpiredOrRevoked
    case relayUnavailable
    case serverMaintenance
    case incompatibleResponse

    var allowsGroupCreation: Bool { self == .ready }

    var allowsPairing: Bool {
        switch self {
        case .ready, .trialOrLicenseRequired, .licenseExpiredOrRevoked:
            true
        default:
            false
        }
    }

    var guidance: String? {
        switch self {
        case .checking:
            L10n.string("clipboard.sync.device.availability.checking", "Geräte-Sync wird geprüft …")
        case .ready:
            nil
        case .relayNotConfigured:
            L10n.string(
                "clipboard.sync.device.availability.notConfigured",
                "In diesem Build fehlt der Geräte-Sync-Endpoint. Installiere einen korrekt konfigurierten DisplayPilot-Build."
            )
        case .invalidEndpoint:
            L10n.string(
                "clipboard.sync.device.availability.invalidEndpoint",
                "Der konfigurierte Geräte-Sync-Endpoint ist ungültig. Prüfe die Build-Konfiguration."
            )
        case .trialOrLicenseRequired:
            L10n.string(
                "clipboard.sync.device.availability.licenseRequired",
                "Zum Erstellen einer Gruppe muss zuerst der enthaltene Testzeitraum oder deine DisplayPilot-Lizenz aktiviert werden. Eine separate Sync-Lizenz ist nicht erforderlich."
            )
        case .licenseExpiredOrRevoked:
            L10n.string(
                "clipboard.sync.device.availability.licenseInactive",
                "Dein Testzeitraum oder deine DisplayPilot-Lizenz ist nicht mehr aktiv. Aktiviere DisplayPilot erneut; eine separate Sync-Lizenz ist nicht erforderlich."
            )
        case .relayUnavailable:
            L10n.string(
                "clipboard.sync.device.availability.unavailable",
                "Der Geräte-Sync-Server ist nicht erreichbar. Prüfe deine Verbindung und versuche es erneut."
            )
        case .serverMaintenance:
            L10n.string(
                "clipboard.sync.device.availability.maintenance",
                "Der Geräte-Sync wird gerade gewartet. Versuche es später erneut."
            )
        case .incompatibleResponse:
            L10n.string(
                "clipboard.sync.device.availability.incompatible",
                "Dieser DisplayPilot-Build und der Geräte-Sync-Server sind nicht kompatibel. Prüfe auf Updates."
            )
        }
    }
}

enum DeviceSyncError: LocalizedError, Equatable {
    case notConfigured
    case relayNotConfigured
    case invalidEndpoint
    case trialOrLicenseRequired
    case licenseExpiredOrRevoked
    case invalidPairingCode
    case invalidRecoveryCode
    case pairingExpired
    case pairingAlreadyUsed
    case pairingNotApproved
    case pairingProofInvalid
    case invalidServerResponse
    case deviceRevoked
    case keyEpochUnavailable
    case relayUnavailable
    case serverMaintenance
    case incompatibleResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured: L10n.string("clipboard.sync.device.error.notConfigured", "Der Geräte-Sync ist noch nicht eingerichtet.")
        case .relayNotConfigured:
            L10n.string("clipboard.sync.device.error.relayNotConfigured", "In diesem Build fehlt der Geräte-Sync-Endpoint.")
        case .invalidEndpoint:
            L10n.string("clipboard.sync.device.error.invalidEndpoint", "Der Geräte-Sync-Endpoint ist ungültig konfiguriert.")
        case .trialOrLicenseRequired:
            L10n.string("clipboard.sync.device.error.licenseRequired", "Aktiviere zuerst den Testzeitraum oder deine DisplayPilot-Lizenz.")
        case .licenseExpiredOrRevoked:
            L10n.string("clipboard.sync.device.error.licenseInactive", "Deine DisplayPilot-Lizenz oder dein Testzeitraum ist abgelaufen oder wurde widerrufen.")
        case .invalidPairingCode: L10n.string("clipboard.sync.device.error.invalidCode", "Der Verbindungscode ist ungültig.")
        case .invalidRecoveryCode: L10n.string("clipboard.sync.device.error.invalidRecovery", "Der Wiederherstellungscode ist ungültig oder veraltet.")
        case .pairingExpired: L10n.string("clipboard.sync.device.error.expired", "Der Verbindungscode ist abgelaufen.")
        case .pairingAlreadyUsed: L10n.string("clipboard.sync.device.error.used", "Der Verbindungscode wurde bereits verwendet.")
        case .pairingNotApproved: L10n.string("clipboard.sync.device.error.pending", "Das andere Gerät hat die Verbindung noch nicht bestätigt.")
        case .pairingProofInvalid: L10n.string("clipboard.sync.device.error.proof", "Die Sicherheitsprüfung der Geräteverbindung ist fehlgeschlagen.")
        case .invalidServerResponse: L10n.string("clipboard.sync.device.error.response", "Der Geräte-Sync hat eine ungültige Antwort erhalten.")
        case .deviceRevoked: L10n.string("clipboard.sync.device.error.revoked", "Dieses Gerät wurde aus der Sync-Gruppe entfernt.")
        case .keyEpochUnavailable: L10n.string("clipboard.sync.device.error.keyEpoch", "Der benötigte Gruppenschlüssel ist auf diesem Gerät nicht verfügbar.")
        case .relayUnavailable: L10n.string("clipboard.sync.device.error.unavailable", "Der DisplayPilot Geräte-Sync ist vorübergehend nicht erreichbar.")
        case .serverMaintenance:
            L10n.string("clipboard.sync.device.error.maintenance", "Der DisplayPilot Geräte-Sync wird gerade gewartet.")
        case .incompatibleResponse:
            L10n.string("clipboard.sync.device.error.incompatible", "Dieser DisplayPilot-Build und der Geräte-Sync-Server sind nicht kompatibel.")
        }
    }
}
