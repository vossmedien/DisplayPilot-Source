import Foundation

enum PermissionKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case accessibility
    case inputMonitoring
    case screenRecording
    case microphone
    case camera
    case speechRecognition
    case loginItems
    case localNetwork

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility:
            L10n.string("permission.accessibility.title", "Bedienungshilfen")
        case .inputMonitoring:
            L10n.string("permission.inputMonitoring.title", "Eingabeüberwachung")
        case .screenRecording:
            L10n.string("permission.screenRecording.title", "Bildschirmaufnahme")
        case .microphone:
            L10n.string("permission.microphone.title", "Mikrofon")
        case .camera:
            L10n.string("permission.camera.title", "Kamera")
        case .speechRecognition:
            L10n.string("permission.speechRecognition.title", "Spracherkennung")
        case .loginItems:
            L10n.string("permission.loginItems.title", "Login Items")
        case .localNetwork:
            L10n.string("permission.localNetwork.title", "Lokales Netzwerk")
        }
    }

    var detail: String {
        switch self {
        case .accessibility:
            L10n.string(
                "permission.accessibility.detail",
                "Erforderlich für Fenster holen, Fensterlayouts, Fenster-Snapping, Fenster-Fokus-Automationen und die Organisation fremder Statussymbole."
            )
        case .inputMonitoring:
            L10n.string(
                "permission.inputMonitoring.detail",
                "Erforderlich für globale Tastensteuerung, Helligkeitstasten pro Cursor-Monitor, TV/Monitor-Lautstärke per Mac-Tasten, den Fensterwechsler und die optionale editierbare Cursor-Spur im Recorder."
            )
        case .screenRecording:
            L10n.string(
                "permission.screenRecording.detail",
                "Erforderlich für Recorder-Aufnahmen und Live-Vorschauen im Fensterwechsler. Ohne Freigabe kann der Recorder keine Quelle aufzeichnen; der Fensterwechsler bleibt mit App-Icons und Titeln nutzbar."
            )
        case .microphone:
            L10n.string(
                "permission.microphone.detail",
                "Optional für eine separat bearbeitbare Mikrofonspur im Recorder. Ohne Freigabe bleibt die Bildschirmaufnahme verfügbar."
            )
        case .camera:
            L10n.string(
                "permission.camera.detail",
                "Optional für eine separat bearbeitbare Kameraspur im Recorder. Ohne Freigabe bleibt die Bildschirmaufnahme verfügbar."
            )
        case .speechRecognition:
            L10n.string(
                "permission.speechRecognition.detail",
                "Optional für lokale Transkription mit Apple Speech. Ohne Freigabe sind manuelle Kapitel und ausdrücklich konfigurierte andere Provider weiterhin nutzbar."
            )
        case .loginItems:
            L10n.string(
                "permission.loginItems.detail",
                "Erlaubt DisplayPilot, beim Login automatisch im Menüleistenmodus zu starten."
            )
        case .localNetwork:
            L10n.string(
                "permission.localNetwork.detail",
                "Erforderlich für LG webOS sowie Verbindung, Pairing und Upload zu einem selbst gehosteten Video-Hub im lokalen Netzwerk."
            )
        }
    }

    var affectedFeatures: [String] {
        switch self {
        case .accessibility:
            [
                L10n.string("permission.feature.windowRecovery", "Fenster holen/zurückschicken"),
                L10n.string("permission.feature.windowLayouts", "Fensterlayouts"),
                L10n.string("permission.feature.windowSnapping", "Fenster-Snapping"),
                L10n.string("permission.feature.windowFocusAutomations", "Fenster-Fokus-Automationen"),
                L10n.string("permission.feature.menuBarControl", "Statussymbole organisieren"),
                L10n.string("permission.feature.finderCutPaste", "Dateien im Finder ausschneiden")
            ]
        case .inputMonitoring:
            [
                L10n.string("permission.feature.focusedBrightnessKeys", "Helligkeitstasten pro Cursor-Monitor"),
                L10n.string("permission.feature.focusedVolumeKeys", "TV/Monitor-Lautstärke per Mac-Tasten"),
                L10n.string("permission.feature.windowSwitcherShortcut", "Fensterwechsler-Shortcut"),
                L10n.string("permission.feature.finderCutPaste", "Dateien im Finder ausschneiden"),
                L10n.string("permission.feature.recorderCursorEvents", "Editierbare Cursor- und Klickspur im Recorder")
            ]
        case .screenRecording:
            [
                L10n.string("permission.feature.recorderCapture", "Bildschirmaufnahme im Recorder"),
                L10n.string("permission.feature.windowSwitcherPreviews", "Fenstervorschauen"),
                L10n.string("permission.feature.previewSearch", "Visuelle Fenstersuche")
            ]
        case .microphone:
            [L10n.string("permission.feature.recorderMicrophone", "Mikrofonspur im Recorder")]
        case .camera:
            [L10n.string("permission.feature.recorderCamera", "Kameraspur im Recorder")]
        case .speechRecognition:
            [L10n.string("permission.feature.recorderTranscription", "Lokale Recorder-Transkription")]
        case .loginItems:
            [
                L10n.string("permission.feature.launchAtLogin", "Launch at Login")
            ]
        case .localNetwork:
            [
                L10n.string("permission.feature.lgDiscovery", "LG webOS Discovery"),
                L10n.string("permission.feature.lgPairing", "LG Pairing"),
                L10n.string("permission.feature.inputSwitching", "Input-Wechsel"),
                L10n.string("permission.feature.recorderHub", "Selbst gehosteten Video-Hub verbinden und hochladen")
            ]
        }
    }

    var affectedFeaturesTitle: String {
        L10n.format(
            "permission.affectedFeatures",
            "Betroffene Funktionen: %@",
            affectedFeatures.joined(separator: ", ")
        )
    }

    var systemImage: String {
        switch self {
        case .accessibility:
            "hand.raised"
        case .inputMonitoring:
            "keyboard"
        case .screenRecording:
            "rectangle.on.rectangle.angled"
        case .microphone:
            "mic"
        case .camera:
            "camera"
        case .speechRecognition:
            "waveform.and.mic"
        case .loginItems:
            "person.crop.circle.badge.checkmark"
        case .localNetwork:
            "network"
        }
    }

    var isOptionalRecorderPermission: Bool {
        switch self {
        case .microphone, .camera, .speechRecognition:
            true
        default:
            false
        }
    }
}

enum PermissionGrantState: String, Codable, Sendable {
    case granted
    case missing
    case needsApproval
    case systemManaged
    case unknown

    var title: String {
        switch self {
        case .granted:
            L10n.string("permission.state.granted", "Aktiv")
        case .missing:
            L10n.string("permission.state.missing", "Fehlt")
        case .needsApproval:
            L10n.string("permission.state.needsApproval", "Bestätigung nötig")
        case .systemManaged:
            L10n.string("permission.state.systemManaged", "Von macOS verwaltet")
        case .unknown:
            L10n.string("permission.state.unknown", "Nicht auslesbar")
        }
    }
}

struct PermissionItem: Identifiable, Codable, Equatable, Sendable {
    let kind: PermissionKind
    let state: PermissionGrantState
    let technicalDetail: String

    var id: PermissionKind { kind }
    var isGranted: Bool { state == .granted }
}
