import SwiftUI

struct AutomationSettingsSection: View {
    @ObservedObject var automationStore: AutomationStore
    @ObservedObject var displayStore: DisplayStore
    @ObservedObject var dimmingStore: DimmingStore
    @ObservedObject var displayNameStore: DisplayNameStore
    @ObservedObject var scalingStore: DisplayScalingStore
    @ObservedObject var workspaceProfileStore: WorkspaceProfileStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var windowSwitcherStore: WindowSwitcherStore
    @ObservedObject var alwaysAwakeStore: AlwaysAwakeStore
    @ObservedObject var hotKeyStore: HotKeyStore
    @ObservedObject var clipboardShelfStore: ClipboardShelfStore
    @ObservedObject var clipboardURLCleanCoordinator: ClipboardURLCleanCoordinator
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var systemHealthStore: SystemHealthStore
    @ObservedObject var commercialStateStore: CommercialStateStore
    @State var showsAdvancedModeWarning = false
    let panelService = AutomationRulePanelService()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            AutomationOverviewPanel(
                totalRuleCount: automationStore.rules.count,
                enabledRuleCount: automationStore.enabledRuleCount,
                dryRunRuleCount: automationStore.rules.filter(\.isDryRun).count,
                isAdvancedModeEnabled: automationStore.isAdvancedModeEnabled,
                lastEventSummary: automationStore.lastEventSummary
            )
            SystemHealthSummaryView(store: systemHealthStore, surfaceID: "automation")
                .id(DisplayPilotFeatureID.systemHealth.rawValue)
            templateQuickStart

            if !shortcutConflicts.isEmpty {
                StatusMessageView(message: shortcutConflictSummary, style: .warning)
            }

            Divider()

            ruleWorkspace

            if let message = automationStore.lastMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("automation-last-message")
            }

            if let error = automationStore.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear {
            displayStore.refresh()
            if dimmingStore.displays.isEmpty {
                dimmingStore.refreshDisplays()
            }
            scalingStore.refresh(displays: dimmingStore.displays)
        }
        .alert(
            L10n.string("automation.advanced.warning.title", "Erweiterten Modus aktivieren?"),
            isPresented: $showsAdvancedModeWarning
        ) {
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
            Button(L10n.string("automation.advanced.enable", "Aktivieren"), role: .destructive) {
                automationStore.setAdvancedModeEnabled(true)
            }
        } message: {
            Text(L10n.string(
                "automation.advanced.warning.message",
                "Befehlsaktionen können Programme auf diesem Mac starten. Verwende nur selbst geprüfte Programme und Argumente."
            ))
        }
    }

    private var ruleWorkspace: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ruleList
                    .frame(width: 270)

                Divider()

                ruleDetail
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(minWidth: 820, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 12) {
                ruleList
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                Divider()

                ruleDetail
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}
