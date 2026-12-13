import Foundation

extension WorkspaceProfileSettingsSection {
    func groupNotice(_ group: WorkspaceBuilderGroup, profile: WorkspaceProfile) -> WorkspaceBuilderGroupNotice? {
        WorkspaceBuilderGroupNotice.resolve(
            for: group,
            context: groupNoticeContext(profile: profile)
        )
    }

    private func groupNoticeContext(profile: WorkspaceProfile) -> WorkspaceBuilderGroupNoticeContext {
        let displays = dimmingStore.displays
        let inputDevices = inputSwitchStore.connectedDevices(for: displays)
        let hasAccessibility = permissionStore.items.first { $0.kind == .accessibility }?.isGranted ?? false
        let hasScreenRecording = permissionStore.items.first { $0.kind == .screenRecording }?.isGranted ?? false

        return WorkspaceBuilderGroupNoticeContext(
            hasDisplays: !displays.isEmpty,
            hasExternalDisplays: displays.contains { !$0.isBuiltIn },
            hasInputRoutes: !inputSwitchStore.routingProfiles.isEmpty,
            hasConnectedInputDisplays: !inputDevices.isEmpty,
            hasScalingOptions: displays.contains { !scalingStore.options(for: $0).isEmpty },
            hasAccessibilityPermission: hasAccessibility,
            hasScreenRecordingPermission: hasScreenRecording,
            windowLayoutCount: windowLayoutStore.snapshots.count,
            automationRuleCount: automationRuleCount(for: profile)
        )
    }
}
