import SwiftUI

struct WorkspaceProfileSettingsSection: View {
    @ObservedObject var workspaceProfileStore: WorkspaceProfileStore
    @ObservedObject var displayStore: DisplayStore
    @ObservedObject var dimmingStore: DimmingStore
    @ObservedObject var scalingStore: DisplayScalingStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var displayNameStore: DisplayNameStore
    @ObservedObject var hardwareStore: DisplayHardwareStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var windowSwitcherStore: WindowSwitcherStore
    @ObservedObject var alwaysAwakeStore: AlwaysAwakeStore
    @ObservedObject var automationStore: AutomationStore
    @ObservedObject var workspaceAutopilotStore: WorkspaceAutopilotStore
    @ObservedObject var menuBarControlStore: MenuBarControlStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore

    let panelService = WorkspaceProfilePanelService()
    @State var editingProfileID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            intro
            Button {
                _ = DisplayPilotActionRuntime.shared.execute(.showProjectWorkflow)
            } label: {
                Label(L10n.string("project.workflow.new", "Neues Projekt"), systemImage: "folder.badge.plus")
            }
            .accessibilityIdentifier("workspace-new-project")
            problemStates
            if workspaceAutopilotStore.previewPlan != nil || workspaceAutopilotStore.canUndo {
                WorkspaceAutopilotPreviewCard(store: workspaceAutopilotStore)
            }
            if editingProfileID == nil {
                profileOverview
            } else {
                selectedProfileBuilder
            }
            statusMessages
        }
        .onAppear {
            dimmingStore.refreshDisplays()
            scalingStore.refresh(displays: dimmingStore.displays)
        }
    }

    var groupColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 260, maximum: 380), spacing: 10)]
    }

    var visibleDisplayPresets: [DisplayPreset] {
        DisplayPreset.visible(for: dimmingStore.displays)
    }

    var isApplyDisabled: Bool {
        displayStore.isWorking || inputSwitchStore.isWorking || scalingStore.isWorking ||
            windowLayoutStore.isWorking || workspaceAutopilotStore.isRunning
    }
}
