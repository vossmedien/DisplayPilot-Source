import CoreGraphics
import Foundation

extension NativeDisplayClient {
    func applyRememberedDisplayLayout(_ layout: RememberedDisplayLayout) throws {
        let onlineDisplays = try onlineDisplayIDs()
        try applyRememberedDisplayLayout(layout, onlineDisplays: onlineDisplays)
        settleAfterDisplayConfiguration()
    }

    func applyRememberedDisplayLayout(
        _ layout: RememberedDisplayLayout,
        onlineDisplays: [CGDirectDisplayID]
    ) throws {
        try applyUntilDisplayConfigurationConverges(
            expectedWorkspaceDisplayIDs: Set(onlineDisplays),
            onlineDisplays: onlineDisplays,
            operation: "remembered display layout",
            additionalValidation: {
                try layout.hasSameGeometry(as: snapshot())
            }
        ) {
            try applyRememberedDisplayLayoutOnce(layout, onlineDisplays: onlineDisplays)
        }
    }

    private func applyRememberedDisplayLayoutOnce(
        _ layout: RememberedDisplayLayout,
        onlineDisplays: [CGDirectDisplayID]
    ) throws {
        let activeDisplays = (try? activeDisplayIDs()) ?? onlineDisplays
        let connections = displayConnections(
            onlineDisplays: onlineDisplays,
            activeDisplays: activeDisplays
        )
        guard let remappedLayout = layout.remapped(to: connections) else {
            throw NativeDisplayError.missingDisplay(0)
        }

        let targets = displayTargets(onlineDisplays: onlineDisplays)
        guard Set(targets.keys) == Set(remappedLayout.displays.map(\.displayKey)) else {
            throw NativeDisplayError.missingDisplay(0)
        }

        try prepareDisplaysForIndependentConfiguration(onlineDisplays)

        var config: CGDisplayConfigRef?
        var error = CGBeginDisplayConfiguration(&config)
        guard error == .success, let config else {
            throw NativeDisplayError.configurationFailed(error)
        }

        do {
            for placement in remappedLayout.displays {
                guard let displayID = targets[placement.displayKey] else {
                    throw NativeDisplayError.missingDisplay(0)
                }
                try configureDisplay(
                    DisplayTarget(
                        id: displayID,
                        width: placement.width,
                        height: placement.height,
                        refreshRate: placement.refreshRate,
                        origin: placement.origin.cgPoint
                    ),
                    in: config
                )
            }

            error = CGCompleteDisplayConfiguration(config, .permanently)
            guard error == .success else {
                throw NativeDisplayError.configurationFailed(error)
            }
            DisplayPilotLog.display.info("Remembered display layout applied")
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
    }

    func rememberedLayout(
        for onlineDisplays: [CGDirectDisplayID],
        rememberedLayouts: [String: RememberedDisplayLayout]
    ) -> RememberedDisplayLayout? {
        let activeDisplays = (try? activeDisplayIDs()) ?? onlineDisplays
        let connections = displayConnections(
            onlineDisplays: onlineDisplays,
            activeDisplays: activeDisplays
        )
        return RememberedDisplayLayout.bestMatch(
            for: connections,
            in: rememberedLayouts
        )
    }

    func displayTargets(onlineDisplays: [CGDirectDisplayID]) -> [String: CGDirectDisplayID] {
        Dictionary(uniqueKeysWithValues: onlineDisplays.map { displayID in
            (
                DisplayConnection.key(displayID: displayID, persistentID: persistentID(for: displayID)),
                displayID
            )
        })
    }
}
