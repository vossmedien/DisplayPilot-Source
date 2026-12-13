import SwiftUI

extension AutomationSettingsSection {
    var conditionDisplayTargets: [AutomationDisplayTarget] {
        guard !displayStore.snapshot.displays.isEmpty else {
            return actionDisplayTargets
        }

        let visibleDisplaysByKey = Dictionary(uniqueKeysWithValues: dimmingStore.displays.map { display in
            (DisplayConnection.key(for: display), display)
        })

        return displayStore.snapshot.displays.sorted { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn {
                return lhs.isBuiltIn
            }

            if lhs.frame.minX != rhs.frame.minX {
                return lhs.frame.minX < rhs.frame.minX
            }

            return lhs.displayID < rhs.displayID
        }.map { connection in
            let display = visibleDisplaysByKey[connection.key]
            return AutomationDisplayTarget(
                id: connection.key,
                name: display.map { displayNameStore.displayName(for: $0) } ?? displayName(for: connection)
            )
        }
    }

    var actionDisplayTargets: [AutomationDisplayTarget] {
        dimmingStore.displays.map { display in
            AutomationDisplayTarget(
                id: DisplayConnection.key(for: display),
                name: displayNameStore.displayName(for: display)
            )
        }
    }

    func displayName(for connection: DisplayConnection) -> String {
        if let persistentID = connection.persistentID,
           let identity = DisplayIdentity.identity(forPersistentID: persistentID) {
            return displayNameStore.displayName(for: identity)
        }

        if connection.isBuiltIn {
            return displayNameStore.displayName(for: .builtIn)
        }

        return L10n.format("display.unnamed", "Display %u", connection.displayID)
    }

    var scaleOptions: [String: [DisplayScaleOption]] {
        Dictionary(uniqueKeysWithValues: dimmingStore.displays.map { display in
            (DisplayConnection.key(for: display), scalingStore.options(for: display))
        })
    }

    var displayPresetOptions: [DisplayPreset] {
        DisplayPreset.visible(for: dimmingStore.displays)
    }
}
