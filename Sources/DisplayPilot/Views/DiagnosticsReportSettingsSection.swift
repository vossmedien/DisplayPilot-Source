import SwiftUI

struct DiagnosticsReportSettingsSection: View {
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var displayStore: DisplayStore
    @ObservedObject var dimmingStore: DimmingStore
    @ObservedObject var scalingStore: DisplayScalingStore
    @ObservedObject var hardwareStore: DisplayHardwareStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var workspaceProfileStore: WorkspaceProfileStore
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var windowRecoveryStore: WindowRecoveryStore
    @ObservedObject var automationStore: AutomationStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var hotKeyStore: HotKeyStore
    @ObservedObject var displayNameStore: DisplayNameStore
    @ObservedObject var alwaysAwakeStore: AlwaysAwakeStore
    @ObservedObject var extensionPlatformStore: ExtensionPlatformStore
    @ObservedObject var windowSwitcherStore: WindowSwitcherStore
    @ObservedObject var systemHealthStore: SystemHealthStore

    var featureRuntimeObservations: @MainActor () -> [DisplayPilotFeatureID: FeatureRuntimeObservation] = { [:] }

    let reportFileService = DiagnosticsReportFileService()
    let reportPanelService = DiagnosticsReportPanelService()
    let backupFileService = DisplayPilotBackupFileService()
    let backupPanelService = DisplayPilotBackupPanelService()

    @State var reportText = ""
    @State var compatibilitySummary: DiagnosticsCompatibilitySummary?
    @State var releaseSummary: DiagnosticsReleaseSummary?
    @State var securitySummary: DiagnosticsSecuritySummary?
    @State var recentEvents: [DiagnosticsEvent] = []
    @State var lastMessage: String?
    @State var lastError: String?
    @State var didCopy = false
    @State var isExportingReport = false
    @State var isRunningHardwareScan = false
    @State var isHandlingBackup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(
                    title: L10n.string("diagnostics.report.title", "Diagnose-Export"),
                    systemImage: "doc.text.magnifyingglass"
                )

                Spacer()

                Button {
                    runHardwareScanAndGenerateReport()
                } label: {
                    if isRunningHardwareScan || hardwareStore.isProbingDDCControls || inputSwitchStore.isProbingDDC {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(L10n.string("diagnostics.report.scanAndGenerate", "Hardware-Scan & Bericht"), systemImage: "waveform.path.ecg")
                    }
                }
                .buttonStyle(.glass)
                .disabled(
                    isRunningHardwareScan
                        || hardwareStore.isProbingDDCControls
                        || inputSwitchStore.isProbingDDC
                        || !inputSwitchStore.isDDCProbeEnabled
                )
                .help(L10n.string(
                    "diagnostics.report.scanAndGenerate.help",
                    "Prüft die aktuell angeschlossenen externen Displays per DDC/CI und erstellt danach einen redigierten Diagnosebericht."
                ))

                Button {
                    generateReport()
                } label: {
                    Label(L10n.string("diagnostics.report.generate", "Bericht erstellen"), systemImage: "doc.badge.gearshape")
                }
                .buttonStyle(.glass)

                Button {
                    copyReport()
                } label: {
                    Label(
                        didCopy ? L10n.string("common.copied", "Kopiert") : L10n.string("common.copy", "Kopieren"),
                        systemImage: didCopy ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.glass)
                .disabled(reportText.isEmpty)

                Button {
                    saveReport()
                } label: {
                    Label(L10n.string("common.save", "Sichern"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.glass)
                .disabled(reportText.isEmpty || isExportingReport)
                .help(L10n.string(
                    "diagnostics.report.save.help",
                    "Speichert den redigierten JSON-Bericht als Datei."
                ))
            }

            Text(L10n.string(
                "diagnostics.report.detail",
                "Der Bericht enthält App-Version, macOS-Version, Permissions, Displays, Capabilities, Profilzustand und letzte Fehler. webOS-Keys, Hosts, IPs und MAC-Adressen werden redigiert."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            PermissionDiagnosticsDisclosure(permissionStore: permissionStore)
            SystemHealthSummaryView(store: systemHealthStore, surfaceID: "diagnostics")
            WindowSwitcherSecureInputWarning(health: windowSwitcherStore.keyboardHealth)

            backupSection

            if let securitySummary {
                DiagnosticsSecuritySummaryView(summary: securitySummary)
            }

            if let compatibilitySummary {
                DiagnosticsCompatibilitySummaryView(summary: compatibilitySummary) {
                    copyCompatibilitySummary(compatibilitySummary)
                }
            }

            if let releaseSummary {
                DiagnosticsReleaseSummaryView(summary: releaseSummary) {
                    copyReleaseSummary(releaseSummary)
                }
            }

            WindowActivityView(automationStore: automationStore)

            if !recentEvents.isEmpty {
                recentEventsSection
            }

            if reportText.isEmpty {
                Text(L10n.string("diagnostics.report.empty", "Noch kein Bericht erstellt."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                DisclosureGroup {
                    ScrollView {
                        Text(reportText)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(maxHeight: 260)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } label: {
                    Text(L10n.string("diagnostics.report.technicalDetails", "Technischer JSON-Bericht"))
                        .font(.caption.weight(.medium))
                }
            }

            if let lastMessage {
                StatusMessageView(message: lastMessage, style: .info)
            }

            if let lastError {
                StatusMessageView(message: lastError, style: .error)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear {
            if reportText.isEmpty {
                generateReport()
            }
        }
    }

}
