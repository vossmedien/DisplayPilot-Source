import AppKit
import SwiftUI

extension DiagnosticsReportSettingsSection {
    func generateReport() {
        permissionStore.refresh(inputSwitchStore: inputSwitchStore)
        windowSwitcherStore.refreshKeyboardHealth()

        do {
            let report = DiagnosticsReportService.makeReport(
                permissions: permissionStore.items,
                displayStore: displayStore,
                dimmingStore: dimmingStore,
                hardwareStore: hardwareStore,
                inputSwitchStore: inputSwitchStore,
                workspaceProfileStore: workspaceProfileStore,
                windowLayoutStore: windowLayoutStore,
                windowRecoveryStore: windowRecoveryStore,
                automationStore: automationStore,
                extensionPlatformStore: extensionPlatformStore,
                windowSwitcherKeyboardHealth: windowSwitcherStore.keyboardHealth,
                systemHealthStore: systemHealthStore,
                featureRuntimeObservations: featureRuntimeObservations()
            )
            compatibilitySummary = report.compatibility
            releaseSummary = report.release
            securitySummary = report.security
            recentEvents = report.lastEvents
            reportText = try DiagnosticsReportService.encode(report)
            lastMessage = L10n.string("diagnostics.report.ready", "Diagnosebericht wurde erstellt und kann kopiert oder gesichert werden.")
            lastError = nil
        } catch {
            compatibilitySummary = nil
            releaseSummary = nil
            securitySummary = nil
            recentEvents = []
            lastError = L10n.format(
                "diagnostics.report.failed",
                "Diagnosebericht konnte nicht erstellt werden: %@",
                error.localizedDescription
            )
            lastMessage = nil
        }
    }

    func runHardwareScanAndGenerateReport() {
        guard !isRunningHardwareScan, inputSwitchStore.isDDCProbeEnabled else {
            return
        }

        isRunningHardwareScan = true
        lastMessage = L10n.string("diagnostics.report.scanRunning", "Hardware-Scan läuft.")
        lastError = nil

        Task { @MainActor in
            dimmingStore.refreshDisplays()
            scalingStore.invalidateCache()
            scalingStore.refresh(displays: dimmingStore.displays, force: true)
            hardwareStore.refresh(
                displays: dimmingStore.displays,
                scalingStore: scalingStore,
                inputSwitchStore: inputSwitchStore,
                force: true
            )

            await inputSwitchStore.probeDDCBridgeAsync(displays: dimmingStore.displays)
            await hardwareStore.probeDDCControlsAsync(
                displays: dimmingStore.displays,
                scalingStore: scalingStore,
                inputSwitchStore: inputSwitchStore
            )

            hardwareStore.refresh(
                displays: dimmingStore.displays,
                scalingStore: scalingStore,
                inputSwitchStore: inputSwitchStore,
                force: true
            )
            generateReport()
            isRunningHardwareScan = false
        }
    }

    func copyReport() {
        guard !reportText.isEmpty else {
            return
        }
        Task {
            do {
                try await ClipboardCopyCenter.shared.copyGeneratedText(
                    reportText,
                    title: L10n.string("diagnostics.report.title", "Diagnosebericht")
                )
                didCopy = true
                lastMessage = L10n.string("diagnostics.report.copied", "Diagnosebericht wurde kopiert.")
                lastError = nil
                try? await Task.sleep(for: .seconds(1.4))
                didCopy = false
            } catch {
                lastError = L10n.format(
                    "diagnostics.report.copyFailed",
                    "Diagnosebericht konnte nicht kopiert werden: %@",
                    error.localizedDescription
                )
                lastMessage = nil
            }
        }
    }

    func copyCompatibilitySummary(_ summary: DiagnosticsCompatibilitySummary) {
        do {
            let summaryText = try DiagnosticsReportService.encodeCompatibilitySummary(summary)
            Task {
                do {
                    try await ClipboardCopyCenter.shared.copyGeneratedText(
                        summaryText,
                        title: L10n.string("diagnostics.compatibility.title", "Kompatibilitätsstatus")
                    )
                    lastMessage = L10n.string("diagnostics.compatibility.copied", "Kompatibilitätsstatus wurde kopiert.")
                    lastError = nil
                } catch {
                    lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                    lastMessage = nil
                }
            }
        } catch {
            lastError = L10n.format(
                "diagnostics.compatibility.copyFailed",
                "Kompatibilitätsstatus konnte nicht kopiert werden: %@",
                error.localizedDescription
            )
            lastMessage = nil
        }
    }

    func copyReleaseSummary(_ summary: DiagnosticsReleaseSummary) {
        do {
            let summaryText = try ReleaseReadinessService.encodeSummary(summary)
            Task {
                do {
                    try await ClipboardCopyCenter.shared.copyGeneratedText(
                        summaryText,
                        title: L10n.string("diagnostics.release.title", "Release-Status")
                    )
                    lastMessage = L10n.string("diagnostics.release.copied", "Release-Status wurde kopiert.")
                    lastError = nil
                } catch {
                    lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                    lastMessage = nil
                }
            }
        } catch {
            lastError = L10n.format(
                "diagnostics.release.copyFailed",
                "Release-Status konnte nicht kopiert werden: %@",
                error.localizedDescription
            )
            lastMessage = nil
        }
    }

    func saveReport() {
        guard !reportText.isEmpty, !isExportingReport else {
            return
        }

        isExportingReport = true
        defer {
            isExportingReport = false
        }

        guard let url = reportPanelService.exportURL() else {
            return
        }

        do {
            try reportFileService.export(reportText: reportText, to: url)
            lastMessage = L10n.format(
                "diagnostics.report.saved",
                "Diagnosebericht wurde gesichert: %@",
                url.lastPathComponent
            )
            lastError = nil
        } catch {
            lastError = L10n.format(
                "diagnostics.report.saveFailed",
                "Diagnosebericht konnte nicht gesichert werden: %@",
                error.localizedDescription
            )
            lastMessage = nil
        }
    }
}
