import Foundation

extension DisplayPopoverView {
    func activationStatus(for display: ManagedExternalDisplay) -> DisplayActivationStatus {
        if let connection = store.snapshot.displays.first(where: { $0.persistentID == display.identity.id }) {
            return connection.isWorkspaceActive ? .active : .inactive
        }

        guard let activeExternalDisplays = store.snapshot.state.activeExternalDisplays else {
            return .unknown
        }

        return activeExternalDisplays.contains(display) ? .active : .inactive
    }

    func activationStatus(for display: DimmableDisplay) -> DisplayActivationStatus {
        let key = DisplayConnection.key(for: display)
        if let connection = store.snapshot.displays.first(where: { $0.key == key || $0.displayID == display.id }) {
            return connection.isWorkspaceActive ? .active : .inactive
        }

        return .unknown
    }
}
