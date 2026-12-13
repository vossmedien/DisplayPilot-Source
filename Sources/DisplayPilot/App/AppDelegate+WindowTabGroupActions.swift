import Foundation

extension AppDelegate {
    func windowTabAvailability(
        groupID: String,
        memberID: String? = nil
    ) -> DisplayPilotCommandAvailability {
        guard container.settingsStore.settings.windowManagement.isWindowTabGroupsEnabled else {
            return featureAvailability(
                isEnabled: false,
                title: L10n.string("feature.core.windowTabGroups.title", "Fenster-Tabs")
            )
        }
        let permission = requiredPermissionAvailability([.accessibility])
        guard permission.isExecutable,
              let group = container.windowTabGroupStore.group(withID: groupID)
        else { return permission.isExecutable ? .unavailable(unavailableWindowTabMessage) : permission }
        if let memberID {
            guard let member = group.members.first(where: { $0.id == memberID }),
                  container.windowTabGroupStore.isAvailable(member)
            else { return .unavailable(unavailableWindowTabMessage) }
        } else if !group.members.contains(where: container.windowTabGroupStore.isAvailable) {
            return .unavailable(unavailableWindowTabMessage)
        }
        return .available
    }

    func performWindowTabSelection(groupID: String, memberID: String) -> DisplayPilotActionResult {
        windowTabResult(container.windowTabGroupStore.select(groupID: groupID, memberID: memberID))
    }

    func performRelativeWindowTabSelection(groupID: String, offset: Int) -> DisplayPilotActionResult {
        windowTabResult(container.windowTabGroupStore.selectRelative(groupID: groupID, offset: offset))
    }

    private func windowTabResult(_ succeeded: Bool) -> DisplayPilotActionResult {
        let store = container.windowTabGroupStore
        let message = succeeded ? store.lastMessage : store.lastError
        return succeeded
            ? .success(message ?? L10n.string("windows.tabGroups.selected.generic", "Fenster-Tab aktiviert."))
            : .failure(message ?? unavailableWindowTabMessage)
    }

    private var unavailableWindowTabMessage: String {
        L10n.string(
            "windows.tabGroups.error.unavailable",
            "Dieses Gruppenfenster ist momentan nicht verfügbar."
        )
    }
}
