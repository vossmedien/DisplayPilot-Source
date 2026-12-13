import Foundation

extension DiagnosticsReportService {
    static func compatibilityQAChecks(
        externalReports: [DiagnosticsDisplayCompatibility],
        operationalContext: DiagnosticsOperationalQAContext?
    ) -> [DiagnosticsQACheck] {
        var checks: [DiagnosticsQACheck] = []

        if externalReports.isEmpty {
            checks.append(DiagnosticsQACheck(
                id: "connect-external-displays",
                level: "info",
                title: L10n.string("diagnostics.qa.connectDisplays.title", "Externe Displays verbinden"),
                detail: L10n.string(
                    "diagnostics.qa.connectDisplays.detail",
                    "Aktuell ist nur das interne Display sichtbar. Verbinde die Zielmonitore und führe dann Hardware-Scan & Bericht aus."
                )
            ))
            return checks + operationalQAChecks(context: operationalContext)
        }

        if externalReports.contains(where: { $0.ddcState == "unknown" }) {
            checks.append(DiagnosticsQACheck(
                id: "run-hardware-probe",
                level: "action",
                title: L10n.string("diagnostics.qa.runHardwareProbe.title", "Hardware prüfen"),
                detail: L10n.string(
                    "diagnostics.qa.runHardwareProbe.detail",
                    "Mindestens ein externes Display hat noch unbekannte DDC/CI-Unterstützung. Führe Hardware-Scan & Bericht aus, während alle Zielmonitore verbunden sind."
                )
            ))
        }

        if externalReports.contains(where: { $0.brightnessBackend == DisplayCapabilityBackend.softwareDimming.rawValue }) {
            checks.append(DiagnosticsQACheck(
                id: "verify-hardware-brightness",
                level: "warning",
                title: L10n.string("diagnostics.qa.verifyBrightness.title", "Hardware-Helligkeit prüfen"),
                detail: L10n.string(
                    "diagnostics.qa.verifyBrightness.detail",
                    "Mindestens ein externes Display nutzt aktuell Software-Abdunklung. Teste DDC/CI-Helligkeit, bevor echte Monitor-Helligkeit als verfügbar gilt."
                )
            ))
        }

        if externalReports.contains(where: { $0.inputSwitchingState != DisplayCapabilityState.supported.rawValue }) {
            checks.append(DiagnosticsQACheck(
                id: "verify-input-switching",
                level: "warning",
                title: L10n.string("diagnostics.qa.verifyInputSwitching.title", "Input-Wechsel prüfen"),
                detail: L10n.string(
                    "diagnostics.qa.verifyInputSwitching.detail",
                    "Input-Wechsel ist nicht für jedes externe Display bestätigt. Teste gespeicherte Input-Routen pro Monitor, bevor Sammelprofile genutzt werden."
                )
            ))
        }

        if externalReports.contains(where: { $0.powerState == DisplayCapabilityState.experimental.rawValue }) {
            checks.append(DiagnosticsQACheck(
                id: "treat-power-as-experimental",
                level: "warning",
                title: L10n.string("diagnostics.qa.powerExperimental.title", "Physisches Power experimentell behandeln"),
                detail: L10n.string(
                    "diagnostics.qa.powerExperimental.detail",
                    "Physisches Ein/Ausschalten ist monitorabhängig. Prüfe das Aufwecken nach dem Ausschalten, bevor du es im Alltag nutzt."
                )
            ))
        }

        if checks.isEmpty {
            checks.append(DiagnosticsQACheck(
                id: "run-profile-smoke-test",
                level: "info",
                title: L10n.string("diagnostics.qa.profileSmoke.title", "Profil-Smoke-Test ausführen"),
                detail: L10n.string(
                    "diagnostics.qa.profileSmoke.detail",
                    "Die Hardware-Backends wirken bereit. Wende jedes Workspace-Profil einmal an und prüfe Layout, Helligkeit, Input-Routing und Fensterwiederherstellung."
                )
            ))
        }

        return checks + operationalQAChecks(context: operationalContext)
    }

    private static func operationalQAChecks(context: DiagnosticsOperationalQAContext?) -> [DiagnosticsQACheck] {
        guard let context else {
            return []
        }

        var checks: [DiagnosticsQACheck] = []

        if context.routePlans.contains(where: { $0.state == .incomplete }) {
            checks.append(DiagnosticsQACheck(
                id: "complete-input-routes",
                level: "action",
                title: L10n.string("diagnostics.qa.completeInputRoutes.title", "Input-Routen vervollständigen"),
                detail: L10n.string(
                    "diagnostics.qa.completeInputRoutes.detail",
                    "Mindestens ein Geräteprofil hat für aktuell verbundene Monitore keine vollständige Input-Zuordnung."
                )
            ))
        }

        if context.workspaceProfileCount == 0 {
            checks.append(DiagnosticsQACheck(
                id: "create-workspace-profile",
                level: "action",
                title: L10n.string("diagnostics.qa.createWorkspace.title", "Workspace-Profil anlegen"),
                detail: L10n.string(
                    "diagnostics.qa.createWorkspace.detail",
                    "Lege mindestens ein Workspace-Profil an, damit Display-Layout, Input-Routing, Skalierung und Fenster gemeinsam angewendet werden können."
                )
            ))
        }

        if context.windowLayoutSnapshotCount == 0 {
            checks.append(DiagnosticsQACheck(
                id: "capture-window-layout",
                level: "info",
                title: L10n.string("diagnostics.qa.captureWindowLayout.title", "Fensterlayout speichern"),
                detail: L10n.string(
                    "diagnostics.qa.captureWindowLayout.detail",
                    "Speichere ein Fensterlayout, wenn Workspace-Profile Fenster später automatisch zurücksetzen sollen."
                )
            ))
        }

        if context.enabledAutomationRuleCount == 0 {
            checks.append(DiagnosticsQACheck(
                id: "enable-automation-smoke-test",
                level: "info",
                title: L10n.string("diagnostics.qa.enableAutomation.title", "Automation aktivieren und testen"),
                detail: L10n.string(
                    "diagnostics.qa.enableAutomation.detail",
                    "Aktiviere zunächst eine risikoarme Vorlage und führe sie im Testmodus aus, bevor produktive Trigger genutzt werden."
                )
            ))
        }

        return checks
    }
}
