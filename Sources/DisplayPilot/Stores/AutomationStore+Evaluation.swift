import Foundation

extension AutomationStore {
    static func evaluationState(
        displayStore: DisplayStore,
        inputSwitchStore: InputSwitchStore,
        dimmingStore: DimmingStore,
        workspaceProfileStore: WorkspaceProfileStore,
        systemHealthSnapshot: SystemHealthSnapshot? = nil
    ) -> AutomationEvaluationState {
        let connectedKeys = displayStore.snapshot.displays.isEmpty
            ? Set(dimmingStore.displays.flatMap(displayKeys(for:)))
            : Set(displayStore.snapshot.displays.flatMap(displayKeys(for:)))
        let cursorKeys = Set(dimmingStore.displays
            .filter { $0.id == dimmingStore.focusedDisplayID }
            .flatMap(displayKeys(for:)))
        let scope = displayStore.snapshot.state.workspaceScope
        let activeKeys = displayStore.snapshot.displays.isEmpty
            ? Set(dimmingStore.displays.flatMap(displayKeys(for:)))
            : Set(displayStore.snapshot.displays.filter(\.isWorkspaceActive).flatMap(displayKeys(for:)))
        let activeExternalDisplays = activeManagedExternalDisplays(
            from: displayStore.snapshot,
            fallback: displayStore.snapshot.state.activeExternalDisplays ?? []
        )

        return AutomationEvaluationState(
            workspaceScope: scope,
            activeExternalDisplays: activeExternalDisplays,
            activeDisplayKeys: activeKeys,
            activeWorkspaceProfileID: workspaceProfileStore.activeProfileID,
            activeInputRouteProfileID: inputSwitchStore.activeRoutingProfileID,
            connectedDisplayKeys: connectedKeys,
            cursorDisplayKeys: cursorKeys,
            systemHealth: systemHealthSnapshot
        )
    }

    static func displayKeys(for display: DimmableDisplay) -> [String] {
        var keys = [
            String(display.id),
            "display-\(display.id)"
        ]

        if let persistentID = display.persistentID {
            keys.append(persistentID)
            if let identity = DisplayIdentity.identity(forPersistentID: persistentID) {
                keys.append(identity.id)
            }
        }

        return Array(Set(keys))
    }

    static func displayKeys(for connection: DisplayConnection) -> [String] {
        var keys = [
            String(connection.displayID),
            "display-\(connection.displayID)",
            connection.key
        ]

        if let persistentID = connection.persistentID {
            keys.append(persistentID)
            if let identity = DisplayIdentity.identity(forPersistentID: persistentID) {
                keys.append(identity.id)
            }
        }

        return Array(Set(keys))
    }

    static func activeManagedExternalDisplays(
        from snapshot: DisplaySnapshot,
        fallback: Set<ManagedExternalDisplay>
    ) -> Set<ManagedExternalDisplay> {
        guard !snapshot.displays.isEmpty else {
            return fallback
        }

        return Set(snapshot.displays.compactMap { connection in
            guard connection.isWorkspaceActive,
                  !connection.isBuiltIn,
                  let persistentID = connection.persistentID
            else {
                return nil
            }

            if persistentID == DisplayIdentity.lg.id {
                return .lg
            }

            if persistentID == DisplayIdentity.ultrawide.id {
                return .ultrawide
            }

            return nil
        })
    }
}
