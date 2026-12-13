import Foundation

extension WindowSwitcherPreviewState {
    var fallbackTitle: String? {
        switch self {
        case .pending:
            L10n.string("windowSwitcher.preview.loading", "Vorschau lädt")
        case .unavailable(.permissionMissing):
            L10n.string("windowSwitcher.preview.permissionMissing.title", "Vorschau erlauben")
        case .unavailable(.captureDeferredByBudget):
            L10n.string("windowSwitcher.preview.captureDeferred.title", "Bei Auswahl laden")
        case .unavailable(.minimized):
            L10n.string("windowSwitcher.preview.minimized.title", "Fenster minimiert")
        case .unavailable(.identityChanged):
            L10n.string("windowSwitcher.preview.identityChanged.title", "Vorschau nicht verfügbar")
        case .unavailable(.privacyProtected):
            L10n.string("windowSwitcher.preview.privacyProtected.title", "Geschützt")
        case .unavailable(.windowReferenceMissing),
             .unavailable(.captureUnsupported),
             .unavailable(.captureFailedRetryable),
             .captured:
            nil
        }
    }

    var fallbackDetail: String? {
        switch self {
        case .pending:
            L10n.string("windowSwitcher.preview.loading.detail", "Live-Vorschau wird gerade geladen.")
        case .unavailable(let reason):
            reason.localizedDetail
        case .captured:
            nil
        }
    }

    var fallbackSystemImage: String {
        switch self {
        case .pending:
            "hourglass"
        case .unavailable(.permissionMissing):
            "lock.open"
        case .unavailable(.captureDeferredByBudget):
            "cursorarrow.click"
        case .unavailable(.minimized):
            "rectangle.compress.vertical"
        case .unavailable(.identityChanged), .unavailable(.captureFailedRetryable):
            "arrow.clockwise"
        case .unavailable(.windowReferenceMissing), .unavailable(.captureUnsupported):
            "photo"
        case .unavailable(.privacyProtected):
            "lock.fill"
        case .captured:
            "photo"
        }
    }

    var unavailableReason: WindowSwitcherPreviewFallbackReason? {
        guard case .unavailable(let reason) = self else { return nil }
        return reason
    }
}

extension WindowSwitcherPreviewFallbackReason {
    var localizedDetail: String {
        switch self {
        case .permissionMissing:
            L10n.string(
                "windowSwitcher.preview.permissionMissing.detail",
                "Bildschirmaufnahme fehlt. Öffne die macOS-Datenschutzeinstellungen, um Live-Vorschauen zu erlauben."
            )
        case .captureDeferredByBudget:
            L10n.string(
                "windowSwitcher.preview.captureDeferred.detail",
                "Diese Vorschau wird geladen, sobald du das Fenster auswählst."
            )
        case .minimized:
            L10n.string(
                "windowSwitcher.preview.minimized.detail",
                "macOS stellt für dieses minimierte Fenster derzeit keine sichere Live-Referenz bereit. Das App-Icon bleibt verfügbar."
            )
        case .windowReferenceMissing:
            L10n.string(
                "windowSwitcher.preview.windowReferenceMissing.detail",
                "Für dieses Fenster ist derzeit keine sichere Live-Referenz verfügbar."
            )
        case .identityChanged:
            L10n.string(
                "windowSwitcher.preview.identityChanged.detail",
                "Das Fenster hat sich während der Zuordnung geändert. DisplayPilot gleicht es einmal neu ab und versucht es beim nächsten Öffnen erneut."
            )
        case .captureFailedRetryable:
            L10n.string(
                "windowSwitcher.preview.captureFailedRetryable.detail",
                "Die Live-Vorschau konnte vorübergehend nicht geladen werden. DisplayPilot versucht es einmal erneut."
            )
        case .captureUnsupported:
            L10n.string(
                "windowSwitcher.preview.captureUnsupported.detail",
                "Dieses Fenster unterstützt keine Live-Vorschau. Das App-Icon bleibt verfügbar."
            )
        case .privacyProtected:
            L10n.string(
                "windowSwitcher.preview.privacyProtected.detail",
                "Privacy Guard schützt die Vorschau dieses Fensters."
            )
        }
    }
}
