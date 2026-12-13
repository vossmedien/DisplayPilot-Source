import CoreGraphics
import Foundation

extension NativeDisplayClient {
    /// Makes `sourceDisplayID` the only workspace. A target that is switched
    /// off (offline), such as the built-in panel after "only the TV", is
    /// switched on first.
    func applySingleWorkspaceDisplay(_ sourceDisplayID: CGDirectDisplayID) throws {
        var onlineDisplays = try onlineDisplayIDs()
        if !onlineDisplays.contains(sourceDisplayID) {
            try switchOnDisplay(sourceDisplayID)
            onlineDisplays = try onlineDisplayIDs()
        }
        guard onlineDisplays.contains(sourceDisplayID) else {
            throw NativeDisplayError.missingDisplay(sourceDisplayID)
        }

        try applyUntilDisplayConfigurationConverges(
            expectedWorkspaceDisplayIDs: [sourceDisplayID],
            onlineDisplays: onlineDisplays,
            operation: "single display"
        ) {
            // Re-read on every attempt: displays switched off by an earlier
            // attempt are offline and must not be switched on again.
            try applyOnlyEnabledWorkspaceDisplay(sourceDisplayID, onlineDisplays: try onlineDisplayIDs())
        }
    }

    /// The built-in panel, also while it is switched off in software.
    func builtInDisplayIDIncludingSwitchedOff() throws -> CGDirectDisplayID {
        let onlineDisplays = try onlineDisplayIDs()
        if let onlineBuiltInID = onlineDisplays.first(where: { CGDisplayIsBuiltin($0) != 0 }) {
            return onlineBuiltInID
        }
        if !Self.isBuiltInLidClosed(),
           let switchedOffBuiltIn = switchedOffDisplayCandidates(onlineDisplays: onlineDisplays)
            .first(where: \.hardwareIdentity.isBuiltIn) {
            return switchedOffBuiltIn.displayID
        }
        throw NativeDisplayError.missingDisplay(builtInDisplayID(in: onlineDisplays))
    }

    private func applyOnlyEnabledWorkspaceDisplay(
        _ sourceDisplayID: CGDirectDisplayID,
        onlineDisplays: [CGDirectDisplayID]
    ) throws {
        try prepareDisplaysForIndependentConfiguration(onlineDisplays)
        try makeSingleWorkspaceSourcePrimary(
            sourceDisplayID,
            onlineDisplays: onlineDisplays
        )
        Thread.sleep(forTimeInterval: 0.2)
        try disableNonSelectedWorkspaceDisplays(
            sourceDisplayID,
            onlineDisplays: onlineDisplays
        )
    }

    private func makeSingleWorkspaceSourcePrimary(
        _ sourceDisplayID: CGDirectDisplayID,
        onlineDisplays: [CGDirectDisplayID]
    ) throws {
        var config: CGDisplayConfigRef?
        var error = CGBeginDisplayConfiguration(&config)
        guard error == .success, let config else {
            throw NativeDisplayError.configurationFailed(error)
        }

        do {
            let otherDisplayIDs = onlineDisplays.filter { $0 != sourceDisplayID }
            let plan = NativeDisplayApplyPlanner.plan(
                onlineDisplays: onlineDisplays,
                builtInID: sourceDisplayID,
                activeExternalDisplayIDs: Set(otherDisplayIDs),
                widthForDisplay: { displayID in
                    CGDisplayBounds(displayID).width
                }
            )

            for item in plan {
                try configureDisplay(
                    DisplayTarget(
                        id: item.displayID,
                        width: nil,
                        height: nil,
                        refreshRate: nil,
                        origin: item.origin
                    ),
                    in: config
                )
            }

            error = CGCompleteDisplayConfiguration(config, .permanently)
            guard error == .success else {
                throw NativeDisplayError.configurationFailed(error)
            }
            DisplayPilotLog.display.info("Apply single display completed")
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
    }

    private func disableNonSelectedWorkspaceDisplays(
        _ sourceDisplayID: CGDirectDisplayID,
        onlineDisplays: [CGDirectDisplayID]
    ) throws {
        for displayID in onlineDisplays where displayID != sourceDisplayID {
            try applyDisplayEnabledStateUntilConverges(displayID, isEnabled: false)
        }
    }
}
