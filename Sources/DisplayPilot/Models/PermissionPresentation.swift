import Foundation

struct PermissionRecoveryGuidance: Equatable, Sendable {
    let status: String
    let steps: [String]
    let actionHint: String
}

extension PermissionKind {
    func recoveryGuidance(for state: PermissionGrantState) -> PermissionRecoveryGuidance {
        if state == .granted {
            return PermissionRecoveryGuidance(
                status: L10n.string(
                    "permission.guidance.granted",
                    "Diese Freigabe ist aktiv. Die zugehörigen Funktionen sind verfügbar."
                ),
                steps: [],
                actionHint: L10n.string(
                    "permission.guidance.review.hint",
                    "Öffnet den passenden Bereich der Systemeinstellungen zum Prüfen."
                )
            )
        }

        return PermissionRecoveryGuidance(
            status: unresolvedStatus(for: state),
            steps: recoverySteps,
            actionHint: L10n.string(
                "permission.guidance.open.hint",
                "Öffnet den passenden Bereich. Kehre danach zu DisplayPilot zurück und aktualisiere den Status."
            )
        )
    }

    private func unresolvedStatus(for state: PermissionGrantState) -> String {
        switch state {
        case .needsApproval:
            L10n.string(
                "permission.guidance.needsApproval",
                "macOS wartet noch auf deine Bestätigung. Betroffene Funktionen bleiben bis dahin ausgeschaltet."
            )
        case .systemManaged:
            L10n.string(
                "permission.guidance.systemManaged",
                "macOS verwaltet diese Freigabe. DisplayPilot kann ihren Zustand nicht zuverlässig direkt auslesen."
            )
        case .unknown:
            L10n.string(
                "permission.guidance.unknown",
                "Der Zustand ist gerade nicht eindeutig. Prüfe die Freigabe und versuche es erneut."
            )
        case .missing:
            L10n.string(
                "permission.guidance.missing",
                "Diese Freigabe fehlt. Betroffene Funktionen bleiben sicher ausgeschaltet."
            )
        case .granted:
            L10n.string("permission.guidance.granted", "Diese Freigabe ist aktiv.")
        }
    }

    private var recoverySteps: [String] {
        switch self {
        case .accessibility:
            [
                L10n.string(
                    "permission.recovery.accessibility.1",
                    "Öffne Datenschutz & Sicherheit > Bedienungshilfen."
                ),
                L10n.string(
                    "permission.recovery.accessibility.2",
                    "Aktiviere DisplayPilot. Ist der Schalter bereits an, schalte ihn einmal aus und wieder ein."
                ),
                L10n.string(
                    "permission.recovery.accessibility.3",
                    "Starte DisplayPilot danach neu und aktualisiere den Status."
                )
            ]
        case .inputMonitoring:
            [
                L10n.string(
                    "permission.recovery.inputMonitoring.1",
                    "Öffne Datenschutz & Sicherheit > Eingabeüberwachung."
                ),
                L10n.string(
                    "permission.recovery.inputMonitoring.2",
                    "Aktiviere DisplayPilot, damit globale Tastenkürzel ankommen."
                ),
                L10n.string(
                    "permission.recovery.inputMonitoring.3",
                    "Beende und öffne DisplayPilot nach einer Änderung erneut."
                )
            ]
        case .screenRecording:
            [
                L10n.string(
                    "permission.recovery.screenRecording.1",
                    "Öffne Datenschutz & Sicherheit > Bildschirm- & Systemaudioaufnahme."
                ),
                L10n.string(
                    "permission.recovery.screenRecording.2",
                    "Aktiviere DisplayPilot nur, wenn du echte Fenstervorschauen verwenden möchtest."
                ),
                L10n.string(
                    "permission.recovery.screenRecording.3",
                    "Starte DisplayPilot neu. Ohne Freigabe bleibt der datensparsame Icon-Modus verfügbar."
                )
            ]
        case .microphone:
            [
                L10n.string("permission.recovery.microphone.1", "Aktiviere die Mikrofonspur erst in den Recorder-Einstellungen."),
                L10n.string("permission.recovery.microphone.2", "Bestätige die macOS-Abfrage oder öffne Datenschutz & Sicherheit > Mikrofon."),
                L10n.string("permission.recovery.microphone.3", "Wähle danach das gewünschte Mikrofon im Recorder erneut aus.")
            ]
        case .camera:
            [
                L10n.string("permission.recovery.camera.1", "Aktiviere die Kameraspur erst in den Recorder-Einstellungen."),
                L10n.string("permission.recovery.camera.2", "Bestätige die macOS-Abfrage oder öffne Datenschutz & Sicherheit > Kamera."),
                L10n.string("permission.recovery.camera.3", "Wähle danach die gewünschte Kamera im Recorder erneut aus.")
            ]
        case .speechRecognition:
            [
                L10n.string("permission.recovery.speechRecognition.1", "Starte die lokale Transkription erst im geöffneten Recorder-Projekt."),
                L10n.string("permission.recovery.speechRecognition.2", "Bestätige die macOS-Abfrage oder öffne Datenschutz & Sicherheit > Spracherkennung."),
                L10n.string("permission.recovery.speechRecognition.3", "Starte die lokale Analyse danach erneut; die Aufnahme selbst bleibt unverändert.")
            ]
        case .loginItems:
            [
                L10n.string(
                    "permission.recovery.loginItems.1",
                    "Öffne Allgemein > Anmeldeobjekte & Erweiterungen."
                ),
                L10n.string(
                    "permission.recovery.loginItems.2",
                    "Erlaube DisplayPilot im Hintergrund, wenn es nach der Anmeldung starten soll."
                ),
                L10n.string(
                    "permission.recovery.loginItems.3",
                    "Aktualisiere den Status nach der Änderung."
                )
            ]
        case .localNetwork:
            [
                L10n.string(
                    "permission.recovery.localNetwork.1",
                    "Starte einmal die LG-Suche oder das Pairing und bestätige die macOS-Abfrage."
                ),
                L10n.string(
                    "permission.recovery.localNetwork.2",
                    "Prüfe danach Datenschutz & Sicherheit > Lokales Netzwerk."
                ),
                L10n.string(
                    "permission.recovery.localNetwork.3",
                    "Verbinde Mac und TV mit demselben lokalen Netzwerk und versuche es erneut."
                )
            ]
        }
    }
}
