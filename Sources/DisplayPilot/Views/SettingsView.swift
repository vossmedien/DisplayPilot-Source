import SwiftUI

struct SettingsView: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var hotKeyStore: HotKeyStore
    @ObservedObject var displayNameStore: DisplayNameStore
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var multiOutputAudioStore: MultiOutputAudioStore
    @ObservedObject var alwaysAwakeStore: AlwaysAwakeStore
    @ObservedObject var workspaceProfileStore: WorkspaceProfileStore
    @ObservedObject var displayStore: DisplayStore
    @ObservedObject var dimmingStore: DimmingStore
    @ObservedObject var adaptiveDisplayStore: AdaptiveDisplayStore
    @ObservedObject var scalingStore: DisplayScalingStore
    @ObservedObject var hardwareStore: DisplayHardwareStore
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var windowTabGroupStore: WindowTabGroupStore
    @ObservedObject var windowSwitcherStore: WindowSwitcherStore
    @ObservedObject var automationStore: AutomationStore
    @ObservedObject var menuBarControlStore: MenuBarControlStore
    @ObservedObject var launchAtLoginStore: LaunchAtLoginStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var privacyGuardStore: PrivacyGuardStore
    @ObservedObject var workspaceAutopilotStore: WorkspaceAutopilotStore
    @ObservedObject var windowRecoveryStore: WindowRecoveryStore
    @ObservedObject var clipboardCaptureStore: ClipboardCaptureStore
    @ObservedObject var clipboardShelfStore: ClipboardShelfStore
    @ObservedObject var clipboardLibraryStore: ClipboardLibraryStore
    @ObservedObject var clipboardSyncStore: ClipboardSyncStore
    @ObservedObject var clipboardTextExpansionCoordinator: ClipboardTextExpansionCoordinator
    @ObservedObject var clipboardURLCleanCoordinator: ClipboardURLCleanCoordinator
    @ObservedObject var extensionPlatformStore: ExtensionPlatformStore
    @ObservedObject var systemHealthStore: SystemHealthStore
    let updateService: UpdateService
    let onOpenFeatureSetup: () -> Void
    @State var selectedSection: SettingsSection?
    @State var expandedGroups = SettingsNavigationPolicy.initiallyExpandedGroups
    @State var featureCenterPresentation = FeatureCenterPresentation()
    @State var selectedFeatureID: DisplayPilotFeatureID?

    init(container: AppContainer, initialSection: SettingsSection? = nil) {
        settingsStore = container.settingsStore
        hotKeyStore = container.hotKeyStore
        displayNameStore = container.displayNameStore
        inputSwitchStore = container.inputSwitchStore
        multiOutputAudioStore = .shared
        alwaysAwakeStore = container.alwaysAwakeStore
        workspaceProfileStore = container.workspaceProfileStore
        displayStore = container.displayStore
        dimmingStore = container.dimmingStore
        adaptiveDisplayStore = container.adaptiveDisplayStore
        scalingStore = container.scalingStore
        hardwareStore = container.hardwareStore
        windowLayoutStore = container.windowLayoutStore
        windowTabGroupStore = container.windowTabGroupStore
        windowSwitcherStore = container.windowSwitcherStore
        automationStore = container.automationStore
        menuBarControlStore = container.menuBarControlStore
        launchAtLoginStore = container.launchAtLoginStore
        permissionStore = container.permissionStore
        privacyGuardStore = container.privacyGuardStore
        workspaceAutopilotStore = container.workspaceAutopilotStore
        windowRecoveryStore = container.windowRecoveryStore
        clipboardCaptureStore = container.clipboardCaptureStore
        clipboardShelfStore = container.clipboardShelfStore
        clipboardLibraryStore = container.clipboardLibraryStore
        clipboardSyncStore = container.clipboardSyncStore
        clipboardTextExpansionCoordinator = container.clipboardTextExpansionCoordinator
        clipboardURLCleanCoordinator = container.clipboardURLCleanCoordinator
        extensionPlatformStore = container.extensionPlatformStore
        systemHealthStore = container.systemHealthStore
        updateService = container.updateService
        onOpenFeatureSetup = { [weak container] in container?.featureSetupWindowController.show() }
        _selectedSection = State(initialValue: initialSection)
        _expandedGroups = State(initialValue: Self.initialExpandedGroups(
            for: initialSection
        ))
    }

    var activeSection: SettingsSection {
        selectedSection ?? SettingsNavigationPolicy.defaultSection
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .frame(minWidth: 960, idealWidth: 1_160)
        .frame(minHeight: 600)
        .task {
            if selectedSection == nil {
                navigate(to: SettingsNavigationPolicy.defaultSection)
            }
            refreshSettingsData()
        }
        .onReceive(NotificationCenter.default.publisher(for: .displayPilotSelectSettingsSection)) { notification in
            guard let rawValue = notification.object as? String,
                  let section = SettingsNavigationPolicy.resolveDeepLink(rawValue)
            else {
                return
            }
            navigate(to: section)
        }
        .onChange(of: activeSection) {
            let interval = DisplayPilotPerformanceTracer.begin("Settings-Navigation", budgetMilliseconds: 100)
            Task { @MainActor in
                await Task.yield()
                DisplayPilotPerformanceTracer.end(interval)
            }
        }
    }

    var sidebar: some View {
        List(selection: sectionSelection) {
            ForEach(SettingsSectionGroup.allCases) { group in
                Section {
                    if expandedGroups.contains(group) {
                        ForEach(group.sections) { section in
                            SettingsSidebarRow(
                                section: section,
                                isSelected: activeSection == section,
                                onSelect: { navigate(to: section) }
                            )
                            .tag(section)
                            .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10))
                            .listRowBackground(Color.clear)
                        }
                    }
                } header: {
                    SettingsSidebarGroupHeader(
                        group: group,
                        isExpanded: expandedGroups.contains(group),
                        canCollapse: SettingsNavigationPolicy.selectionAfterCollapsing(
                            group,
                            activeSection: activeSection
                        ) != nil,
                        onToggle: { toggle(group) }
                    )
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 210, ideal: 245, max: 300)
        .accessibilityIdentifier("settings-sidebar")
    }

    func toggle(_ group: SettingsSectionGroup) {
        if expandedGroups.contains(group) {
            guard let replacement = SettingsNavigationPolicy.selectionAfterCollapsing(
                group,
                activeSection: activeSection
            ) else {
                return
            }
            if replacement != activeSection { navigate(to: replacement) }
            expandedGroups.remove(group)
        } else {
            expandedGroups.insert(group)
        }
    }

}
