import SwiftUI

struct WorkspaceSetupAssistantSection: View {
    @ObservedObject var workspaceProfileStore: WorkspaceProfileStore
    @ObservedObject var displayStore: DisplayStore
    @ObservedObject var dimmingStore: DimmingStore
    @ObservedObject var scalingStore: DisplayScalingStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var displayNameStore: DisplayNameStore
    @ObservedObject var hardwareStore: DisplayHardwareStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var alwaysAwakeStore: AlwaysAwakeStore
    @ObservedObject var automationStore: AutomationStore
    @ObservedObject var workspaceAutopilotStore: WorkspaceAutopilotStore
    @ObservedObject var settingsStore = DisplayPilotSettingsStore.shared

    @State var isExpanded = true
    @State var workspaceName = ""
    @State var hasEditedName = false
    @State var deviceKind: WorkspaceProfileDeviceKind = .thisMac
    @State var selectedPresetID = DisplayPreset.extendedWorkspace.id
    @State var createsInputProfile = false
    @State var remembersCurrentInputs = true
    @State var capturesLayout = true
    @State var capturesBrightness = true
    @State var capturesScaling = true
    @State var capturesPower = false
    @State var capturesAlwaysAwake = true
    @State var capturesWindows = false
    @State var addsAutomationTemplates = true
    @State var appliesAfterCreation = false
    @State var showsPermissionWizard = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                mainControls
                wizardProgressPanel
                displaySummary
                readinessPanel
                captureOptions
                footerActions
            }
            .padding(.top, 8)
        } label: {
            HStack(spacing: 8) {
                Label(
                    L10n.string("workspace.setup.title", "Workspace einrichten"),
                    systemImage: "wand.and.stars"
                )
                .font(.caption.weight(.semibold))

                Spacer()

                Text(setupSummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .onAppear {
            prepareDefaults()
            refreshReadiness()
        }
        .onChange(of: deviceKind) {
            if !hasEditedName {
                workspaceName = defaultWorkspaceName
            }
            createsInputProfile = deviceKind != .thisMac && !connectedInputDevices.isEmpty
        }
        .onChange(of: dimmingStore.displays.map { DisplayConnection.key(for: $0) }.joined(separator: "|")) {
            if !visiblePresetIDs.contains(selectedPresetID) {
                selectedPresetID = DisplayPreset.extendedWorkspace.id
            }
            createsInputProfile = deviceKind != .thisMac && !connectedInputDevices.isEmpty
        }
        .sheet(isPresented: $showsPermissionWizard) {
            PermissionWizardView(
                permissionStore: permissionStore,
                inputSwitchStore: inputSwitchStore,
                plan: .workspaceSetup,
                onStatusChanged: refreshReadiness
            )
        }
    }
}
