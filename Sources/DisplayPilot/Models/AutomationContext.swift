import Foundation

@MainActor
struct AutomationContext {
    let displayStore: DisplayStore
    let inputSwitchStore: InputSwitchStore
    let dimmingStore: DimmingStore
    let scalingStore: DisplayScalingStore
    let workspaceProfileStore: WorkspaceProfileStore
    let windowLayoutStore: WindowLayoutStore
    let windowSwitcherStore: WindowSwitcherStore
    let alwaysAwakeStore: AlwaysAwakeStore
    let processRunner: any ProcessRunning
    let clipboardShelfStore: ClipboardShelfStore?
    let clipboardURLCleanCoordinator: ClipboardURLCleanCoordinator?
    let settingsStore: DisplayPilotSettingsStore?
    let extensionCommandRunner: (any ExtensionCommandRunning)?
    let workspaceAutopilotStore: WorkspaceAutopilotStore?
    let systemHealthStore: SystemHealthStore?
    let featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    let featureMutationAccessProvider: DisplayPilotFeatureRuntimeAccessProvider

    init(
        displayStore: DisplayStore,
        inputSwitchStore: InputSwitchStore,
        dimmingStore: DimmingStore,
        scalingStore: DisplayScalingStore,
        workspaceProfileStore: WorkspaceProfileStore,
        windowLayoutStore: WindowLayoutStore,
        windowSwitcherStore: WindowSwitcherStore,
        alwaysAwakeStore: AlwaysAwakeStore,
        processRunner: any ProcessRunning,
        clipboardShelfStore: ClipboardShelfStore? = nil,
        clipboardURLCleanCoordinator: ClipboardURLCleanCoordinator? = nil,
        settingsStore: DisplayPilotSettingsStore? = nil,
        extensionCommandRunner: (any ExtensionCommandRunning)? = nil,
        workspaceAutopilotStore: WorkspaceAutopilotStore? = nil,
        systemHealthStore: SystemHealthStore? = nil,
        featureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true },
        featureMutationAccessProvider: DisplayPilotFeatureRuntimeAccessProvider? = nil
    ) {
        self.displayStore = displayStore
        self.inputSwitchStore = inputSwitchStore
        self.dimmingStore = dimmingStore
        self.scalingStore = scalingStore
        self.workspaceProfileStore = workspaceProfileStore
        self.windowLayoutStore = windowLayoutStore
        self.windowSwitcherStore = windowSwitcherStore
        self.alwaysAwakeStore = alwaysAwakeStore
        self.processRunner = processRunner
        self.clipboardShelfStore = clipboardShelfStore
        self.clipboardURLCleanCoordinator = clipboardURLCleanCoordinator
        self.settingsStore = settingsStore
        self.extensionCommandRunner = extensionCommandRunner
        self.workspaceAutopilotStore = workspaceAutopilotStore
        self.systemHealthStore = systemHealthStore
        self.featureAccessProvider = featureAccessProvider
        self.featureMutationAccessProvider = featureMutationAccessProvider ?? featureAccessProvider
    }

    func refreshDisplayDependentState() {
        displayStore.refresh()
        dimmingStore.refreshDisplays()
        scalingStore.refresh(displays: dimmingStore.displays)
    }
}
