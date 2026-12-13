import Foundation

extension WorkspaceSetupReadinessSummary {
    static func evaluate(
        displays: [DimmableDisplay],
        compatibility: DiagnosticsCompatibilitySummary,
        permissionItems: [PermissionItem],
        inputDeviceCount: Int,
        workspaceProfileCount: Int,
        windowLayoutCount: Int
    ) -> WorkspaceSetupReadinessSummary {
        let externalDisplays = displays.filter { !$0.isBuiltIn }
        let externalCompatibility = compatibility.displays.filter { !$0.isBuiltIn }
        var items: [WorkspaceSetupReadinessItem] = [
            displayDetectionItem(displays: displays, externalDisplays: externalDisplays),
            permissionItem(permissionItems),
            hardwareScanItem(compatibility: compatibility, externalCompatibility: externalCompatibility)
        ]

        items.append(contentsOf: monitorItems(externalCompatibility))
        items.append(inputRoutingItem(
            externalDisplayCount: externalDisplays.count,
            externalCompatibility: externalCompatibility,
            inputDeviceCount: inputDeviceCount
        ))
        items.append(profileItem(workspaceProfileCount: workspaceProfileCount))
        items.append(windowLayoutItem(permissionItems: permissionItems, windowLayoutCount: windowLayoutCount))
        items.append(qaMatrixItem())

        return WorkspaceSetupReadinessSummary(items: items)
    }
}
