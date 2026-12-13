import SwiftUI

extension SettingsView {
    static func permittedInitialSection(
        _ requestedSection: SettingsSection?,
        allowsApplicationRuntime: Bool
    ) -> SettingsSection? {
        allowsApplicationRuntime ? requestedSection : .license
    }

    static func initialExpandedGroups(
        for section: SettingsSection?
    ) -> Set<SettingsSectionGroup> {
        var groups = SettingsNavigationPolicy.initiallyExpandedGroups
        if let section {
            groups.insert(SettingsNavigationPolicy.group(containing: section))
        }
        return groups
    }

    func refreshSettingsData() {
        guard commercialStateStore.allowsApplicationRuntime else { return }
        dimmingStore.refreshDisplays()
        let hasExternalDisplays = dimmingStore.displays.contains { !$0.isBuiltIn }
        if inputSwitchStore.ddcDiagnostics.isEmpty, hasExternalDisplays {
            inputSwitchStore.probeDDCBridge(displays: dimmingStore.displays)
        } else if !hasExternalDisplays, !inputSwitchStore.ddcDiagnostics.isEmpty {
            inputSwitchStore.probeDDCBridge(displays: dimmingStore.displays)
        }
        scalingStore.refresh(displays: dimmingStore.displays)
        hardwareStore.refresh(
            displays: dimmingStore.displays,
            scalingStore: scalingStore,
            inputSwitchStore: inputSwitchStore
        )
        launchAtLoginStore.refresh()
        permissionStore.refresh(inputSwitchStore: inputSwitchStore)
    }
}
