import Foundation

extension WorkspaceSetupReadinessSummary {
    static func displayDetectionItem(
        displays: [DimmableDisplay],
        externalDisplays: [DimmableDisplay]
    ) -> WorkspaceSetupReadinessItem {
        if displays.isEmpty {
            return WorkspaceSetupReadinessItem(
                id: "display-detection",
                title: L10n.string("workspace.setup.readiness.displays.title", "Displays erkennen"),
                detail: L10n.string("workspace.setup.readiness.displays.empty", "Noch keine Displays gelesen. Öffne das Popover oder aktualisiere die Einstellungen."),
                state: .blocked,
                systemImage: "display.trianglebadge.exclamationmark"
            )
        }

        if externalDisplays.isEmpty {
            return WorkspaceSetupReadinessItem(
                id: "display-detection",
                title: L10n.string("workspace.setup.readiness.displays.title", "Displays erkennen"),
                detail: L10n.string("workspace.setup.readiness.displays.builtInOnly", "Nur das interne Display ist sichtbar. Externe Monitore verbinden und erneut prüfen."),
                state: .action,
                systemImage: "macbook"
            )
        }

        return WorkspaceSetupReadinessItem(
            id: "display-detection",
            title: L10n.string("workspace.setup.readiness.displays.title", "Displays erkennen"),
            detail: L10n.format(
                "workspace.setup.readiness.displays.external",
                "%d externe Monitore erkannt.",
                externalDisplays.count
            ),
            state: .ready,
            systemImage: "display.2"
        )
    }

    static func permissionItem(_ permissionItems: [PermissionItem]) -> WorkspaceSetupReadinessItem {
        let missing = permissionItems.filter { item in
            requiredSetupPermissionKinds.contains(item.kind)
        }
        .filter { !$0.isGranted }

        guard !missing.isEmpty else {
            return WorkspaceSetupReadinessItem(
                id: "permissions",
                title: L10n.string("workspace.setup.readiness.permissions.title", "Berechtigungen"),
                detail: L10n.string("workspace.setup.readiness.permissions.ready", "Fenster, Standardtasten, Fenstervorschauen und Login-Start sind freigegeben."),
                state: .ready,
                systemImage: "checkmark.shield"
            )
        }

        return WorkspaceSetupReadinessItem(
            id: "permissions",
            title: L10n.string("workspace.setup.readiness.permissions.title", "Berechtigungen"),
            detail: L10n.format(
                "workspace.setup.readiness.permissions.missing",
                "Noch prüfen: %@.",
                missing.map { $0.kind.title }.joined(separator: ", ")
            ),
            state: .action,
            systemImage: "hand.raised"
        )
    }

    private static let requiredSetupPermissionKinds: Set<PermissionKind> = [
        .accessibility,
        .inputMonitoring,
        .screenRecording,
        .loginItems
    ]

    static func hardwareScanItem(
        compatibility: DiagnosticsCompatibilitySummary,
        externalCompatibility: [DiagnosticsDisplayCompatibility]
    ) -> WorkspaceSetupReadinessItem {
        if externalCompatibility.isEmpty {
            return WorkspaceSetupReadinessItem(
                id: "hardware-scan",
                title: L10n.string("workspace.setup.readiness.hardware.title", "Hardware-Scan"),
                detail: L10n.string("workspace.setup.readiness.hardware.noExternal", "DDC/CI-Scan startet, sobald externe Monitore verbunden sind."),
                state: .info,
                systemImage: "waveform.path.ecg"
            )
        }

        let unknownCount = externalCompatibility.filter { $0.ddcState == DisplayCapabilityState.unknown.rawValue }.count
        if unknownCount > 0 {
            return WorkspaceSetupReadinessItem(
                id: "hardware-scan",
                title: L10n.string("workspace.setup.readiness.hardware.title", "Hardware-Scan"),
                detail: L10n.format(
                    "workspace.setup.readiness.hardware.unknown",
                    "%d Monitor(e) brauchen noch den DDC/CI-Scan.",
                    unknownCount
                ),
                state: .action,
                systemImage: "waveform.path.ecg"
            )
        }

        if compatibility.overallState == "ready" {
            return WorkspaceSetupReadinessItem(
                id: "hardware-scan",
                title: L10n.string("workspace.setup.readiness.hardware.title", "Hardware-Scan"),
                detail: L10n.string("workspace.setup.readiness.hardware.ready", "Hardware-Backends wurden für die externen Monitore verifiziert."),
                state: .ready,
                systemImage: "checkmark.circle"
            )
        }

        return WorkspaceSetupReadinessItem(
            id: "hardware-scan",
            title: L10n.string("workspace.setup.readiness.hardware.title", "Hardware-Scan"),
            detail: L10n.string("workspace.setup.readiness.hardware.partial", "Grundfunktionen sind verfügbar; einzelne Hardwarefunktionen bleiben modellabhängig."),
            state: .warning,
            systemImage: "exclamationmark.circle"
        )
    }
}
