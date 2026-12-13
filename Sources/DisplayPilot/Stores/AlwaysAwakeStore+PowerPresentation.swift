import DisplayPilotPowerIPC
import Foundation

extension AlwaysAwakeStore {
    static func closedLidError(_ error: Error) -> String {
        switch error as? PowerHelperFailure {
        case .batteryPermissionRequired:
            L10n.string("alwaysAwake.power.batteryPermission", "Netzteil anschließen oder Akkubetrieb bewusst erlauben.")
        case .batteryLow:
            L10n.string("alwaysAwake.power.batteryLow", "Die Sitzung wurde bei 20 Prozent Akku beendet. Schließe das Netzteil an.")
        case .thermalLimit:
            L10n.string("alwaysAwake.power.thermalLimit", "Die Sitzung wurde wegen erhöhter Temperatur beendet.")
        case .notLaptop:
            L10n.string("alwaysAwake.closedDisplay.error.notLaptop", "Der Zuklappmodus ist nur auf einem MacBook verfügbar.")
        case .userSessionEnded:
            L10n.string("alwaysAwake.power.userSessionEnded", "Die Sitzung wurde beim Benutzerwechsel oder Abmelden beendet.")
        case .alreadyManaged:
            L10n.string("alwaysAwake.power.alreadyManaged", "Eine andere Sitzung oder App verwaltet bereits die Energieeinstellungen.")
        case .settingsChanged:
            L10n.string("alwaysAwake.power.settingsChanged", "Die Energieeinstellungen wurden außerhalb dieser Sitzung geändert. Fremde Werte bleiben erhalten.")
        case .restorationPending, .journalUnavailable:
            L10n.string("alwaysAwake.power.restorationPending", "Die Rücknahme ist noch nicht bestätigt. Der Energie-Helfer bleibt zur Wiederherstellung aktiv.")
        case .leaseExpired, .appDisconnected:
            L10n.string("alwaysAwake.power.connectionEnded", "Die Sitzung endete, weil die Verbindung zur App unterbrochen wurde.")
        case .sessionExpired:
            L10n.string("alwaysAwake.expired", "Wachhalten ist planmäßig beendet.")
        case .unsupported:
            L10n.string("alwaysAwake.power.unsupported", "Dieser Mac stellt den benötigten Energie-Schalter nicht überprüfbar bereit.")
        case .signatureInvalid:
            L10n.string("alwaysAwake.power.signatureInvalid", "Die Signatur von App oder Energie-Helfer konnte nicht bestätigt werden.")
        case .helperUnavailable:
            L10n.string("alwaysAwake.power.helperUnavailable", "Der Energie-Helfer ist nicht erreichbar. Prüfe seine Freigabe in den Systemeinstellungen.")
        case .commandTimedOut, .commandFailed:
            L10n.string("alwaysAwake.power.commandFailed", "macOS hat die Energieänderung nicht bestätigt. Eine begonnene Änderung wird zurückgenommen.")
        case .invalidRequest, .notSessionOwner, .none:
            L10n.string("alwaysAwake.power.requestFailed", "Die Zuklapp-Sitzung konnte nicht geändert werden.")
        }
    }

    var closedLidStatusTitle: String {
        switch closedLidSnapshot.state {
        case .active: activeStatusTitle
        case .restoring: L10n.string("alwaysAwake.power.restoring", "Energieeinstellungen werden wiederhergestellt …")
        case .idle: L10n.string("alwaysAwake.power.idle", "Keine Zuklapp-Sitzung aktiv")
        case .unavailable: L10n.string("alwaysAwake.power.unavailable", "Zuklappmodus nicht verfügbar")
        }
    }
}
