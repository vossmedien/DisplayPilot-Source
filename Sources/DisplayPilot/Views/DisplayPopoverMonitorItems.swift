import Foundation

extension DisplayPopoverView {
    var displayMonitorItems: [DisplayMonitorItem] {
        let visibleDisplaysByKey = Dictionary(
            uniqueKeysWithValues: dimmingStore.displays.map { display in
                (DisplayConnection.key(for: display), display)
            }
        )
        let visibleDisplaysByID = Dictionary(
            uniqueKeysWithValues: dimmingStore.displays.map { display in
                (display.id, display)
            }
        )

        guard !store.snapshot.displays.isEmpty else {
            return dimmingStore.displays.map(runtimeMonitorItem)
        }

        let items = sortedSnapshotDisplays().map { connection in
            let display = visibleDisplaysByKey[connection.key] ?? visibleDisplaysByID[connection.displayID]
            let identity = display.flatMap(DisplayIdentity.knownIdentity)
                ?? connection.persistentID.flatMap(DisplayIdentity.identity(forPersistentID:))
            let hardwareDevice = hardwareStore.devices.first { $0.displayID == connection.displayID }
            return DisplayMonitorItem(
                id: connection.key,
                displayID: connection.displayID,
                title: display.map { displayNameStore.displayName(for: $0) } ?? title(for: connection, identity: identity),
                subtitle: hardwareDevice?.currentModeTitle ?? display?.subtitle ?? subtitle(for: connection),
                systemImage: connection.isBuiltIn ? "macbook" : (identity == DisplayIdentity.lg ? "tv" : "display"),
                isActive: connection.isWorkspaceActive,
                isBuiltIn: connection.isBuiltIn,
                badges: capabilityBadges(for: hardwareDevice),
                managedDisplay: connection.managedExternalDisplay
            )
        }
        return items + store.snapshot.disabledDisplays.map(disabledMonitorItem)
    }

    private func disabledMonitorItem(for display: DisabledDisplay) -> DisplayMonitorItem {
        let identity = display.knownIdentity
        return DisplayMonitorItem(
            id: display.id,
            displayID: display.displayID,
            title: identity.map { displayNameStore.displayName(for: $0) }
                ?? L10n.format("display.unnamed", "Display %u", display.displayID),
            subtitle: L10n.string("display.subtitle.switchedOff", "Ausgeschaltet · in macOS ausgeblendet"),
            systemImage: identity == DisplayIdentity.lg ? "tv" : "display",
            isActive: false,
            isBuiltIn: false,
            badges: [],
            managedDisplay: nil,
            isSwitchedOff: true
        )
    }

    func title(for connection: DisplayConnection, identity: DisplayIdentity?) -> String {
        if let identity {
            return displayNameStore.displayName(for: identity)
        }

        if connection.isBuiltIn {
            return displayNameStore.displayName(for: .builtIn)
        }

        return L10n.format("display.unnamed", "Display %u", connection.displayID)
    }

    func subtitle(for connection: DisplayConnection) -> String {
        let width = Int(connection.frame.width.rounded())
        let height = Int(connection.frame.height.rounded())
        if !connection.isWorkspaceActive {
            return L10n.format("display.subtitle.inactive", "Inaktiv · %dx%d", width, height)
        }

        if connection.isBuiltIn {
            return L10n.format("display.subtitle.internal", "Intern · %dx%d", width, height)
        }

        return L10n.format("display.subtitle.external", "Extern · %dx%d", width, height)
    }

    private func runtimeMonitorItem(for display: DimmableDisplay) -> DisplayMonitorItem {
        let identity = DisplayIdentity.knownIdentity(for: display)
        let managedDisplay = display.managedExternalDisplay
        let hardwareDevice = hardwareStore.devices.first { $0.displayID == display.id }
        return DisplayMonitorItem(
            id: DisplayConnection.key(for: display),
            displayID: display.id,
            title: displayNameStore.displayName(for: display),
            subtitle: hardwareDevice?.currentModeTitle ?? display.subtitle,
            systemImage: display.isBuiltIn ? "macbook" : (identity == DisplayIdentity.lg ? "tv" : "display"),
            isActive: true,
            isBuiltIn: display.isBuiltIn,
            badges: capabilityBadges(for: hardwareDevice),
            managedDisplay: managedDisplay
        )
    }

    private func sortedSnapshotDisplays() -> [DisplayConnection] {
        store.snapshot.displays.sorted { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn {
                return lhs.isBuiltIn
            }

            if lhs.frame.minX != rhs.frame.minX {
                return lhs.frame.minX < rhs.frame.minX
            }

            return lhs.displayID < rhs.displayID
        }
    }
}
