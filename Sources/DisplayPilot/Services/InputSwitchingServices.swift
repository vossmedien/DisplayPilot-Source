import Foundation

enum InputSwitchError: LocalizedError, Sendable {
    case missingLGHost
    case invalidLGHost
    case missingWebOSResponse
    case webOSPermissionDenied(String)
    case webOSHostNotLocal
    case webOSCertificateChanged
    case webOSTrustUnavailable
    case unexpectedWebOSResponse(String)
    case ddcUnavailable
    case ddcDisplayNotConnected(String)
    case invalidDDCInputValue(String)
    case ddcOperationFailed(Int32)
    case ddcOperationTimedOut(String)
    case ddcUnsupportedControl(displayName: String, controlName: String)
    case lgDiscoveryFailed
    case invalidWakeOnLANAddress
    case wakeOnLANFailed
    case inputProfilesDisabled
    case inputProfilesAccessRequired
    case displayPowerDisabled
    case displayPowerAccessRequired
    case localNetworkControlDisabled
    case localNetworkControlAccessRequired
    case sessionSecuritySuspended

    var errorDescription: String? {
        switch self {
        case .missingLGHost:
            L10n.string("input.error.missingLGHost", "LG-IP fehlt. Trage sie in den Einstellungen ein.")
        case .invalidLGHost:
            L10n.string("input.error.invalidLGHost", "LG-IP oder Hostname ist ungültig.")
        case .missingWebOSResponse:
            L10n.string("input.error.noWebOSResponse", "Keine Antwort vom LG TV erhalten.")
        case .webOSPermissionDenied(let message):
            L10n.format(
                "input.error.webOSPermissionDenied",
                "LG webOS verweigert die Berechtigung: %@",
                Self.safeWebOSStatus(message)
            )
        case .webOSHostNotLocal:
            L10n.string("input.error.webOSHostNotLocal", "LG webOS ist nur über eine private lokale Adresse oder einen .local-Namen erlaubt.")
        case .webOSCertificateChanged:
            L10n.string("input.error.webOSCertificateChanged", "Das LG-webOS-Zertifikat hat sich geändert. Prüfe den TV und setze die Zertifikatsbindung anschließend zurück.")
        case .webOSTrustUnavailable:
            L10n.string("input.error.webOSTrustUnavailable", "Das LG-webOS-Zertifikat konnte nicht sicher geprüft oder gespeichert werden.")
        case .unexpectedWebOSResponse(let message):
            L10n.format(
                "input.error.unexpectedWebOSResponse",
                "LG webOS Antwort konnte nicht verarbeitet werden: %@",
                Self.safeWebOSStatus(message)
            )
        case .ddcUnavailable:
            L10n.string("input.error.ddcUnavailable", "DDC/CI ist vorbereitet, aber die native IOI2C-Bridge ist noch nicht aktiv.")
        case .ddcDisplayNotConnected(let displayName):
            L10n.format("input.error.ddcDisplayNotConnected", "%@ ist nicht verbunden oder konnte nicht eindeutig erkannt werden.", displayName)
        case .invalidDDCInputValue(let value):
            L10n.format("input.error.invalidDDCInputValue", "DDC/CI Input-Wert ist ungültig: %@.", value)
        case .ddcOperationFailed(let status):
            L10n.format(
                "input.error.ddcOperationFailed",
                "DDC/CI-Befehl fehlgeschlagen: %@ (Status %d).",
                DDCInputSwitchingService.statusDescription(for: status),
                status
            )
        case .ddcOperationTimedOut(let displayName):
            L10n.format("input.error.ddcTimedOut", "DDC/CI-Abfrage für %@ hat zu lange gedauert.", displayName)
        case .ddcUnsupportedControl(let displayName, let controlName):
            L10n.format("input.error.ddcUnsupportedControl", "%@ unterstützt %@ per DDC/CI nicht zuverlässig.", displayName, controlName)
        case .lgDiscoveryFailed:
            L10n.string("input.error.lgDiscoveryFailed", "Kein LG webOS TV im lokalen Netzwerk gefunden.")
        case .invalidWakeOnLANAddress:
            L10n.string("power.error.invalidWakeAddress.safe", "Die Wake-on-LAN-Adresse ist ungültig.")
        case .wakeOnLANFailed:
            L10n.string("power.error.wakeFailed", "Wake-on-LAN-Paket konnte nicht gesendet werden.")
        case .inputProfilesDisabled:
            L10n.string(
                "input.error.inputProfilesDisabled",
                "Eingangsprofile sind im Funktionsbaukasten deaktiviert."
            )
        case .inputProfilesAccessRequired:
            L10n.string(
                "input.error.inputProfilesAccessRequired",
                "Eingangsprofile sind für diese Zugriffsstufe nicht freigeschaltet."
            )
        case .displayPowerDisabled:
            L10n.string(
                "input.error.displayPowerDisabled",
                "Display-Energie ist im Funktionsbaukasten deaktiviert."
            )
        case .displayPowerAccessRequired:
            L10n.string(
                "input.error.displayPowerAccessRequired",
                "Display-Energie ist für diese Zugriffsstufe nicht freigeschaltet."
            )
        case .localNetworkControlDisabled:
            L10n.string(
                "input.error.localNetworkControlDisabled",
                "Die Netzwerk-Displaysteuerung ist im Funktionsbaukasten deaktiviert."
            )
        case .localNetworkControlAccessRequired:
            L10n.string(
                "input.error.localNetworkControlAccessRequired",
                "Die Netzwerk-Displaysteuerung ist für diese Zugriffsstufe nicht freigeschaltet."
            )
        case .sessionSecuritySuspended:
            L10n.string("input.error.sessionSuspended", "Hardware-Aktionen sind während der geschützten Sitzungspause gesperrt.")
        }
    }

    private static func safeWebOSStatus(_ message: String) -> String {
        for status in [400, 401, 403, 404, 408, 429, 500, 502, 503] where message.contains(String(status)) {
            return "HTTP \(status)"
        }
        return L10n.string("input.error.webOSResponse.redacted", "Antwortdetails redigiert")
    }
}

struct InputSwitchResult: Sendable {
    let message: String
    let clientKey: String?
}

struct CurrentInputResult: Sendable {
    let inputID: String?
    let clientKey: String?
}

struct WebOSVolumeResult: Sendable {
    let normalizedVolume: Double
    let isMuted: Bool?
    let clientKey: String?
}

struct DisplayPowerResult: Sendable {
    let message: String
    let clientKey: String?
}
