import CoreGraphics
import Foundation

extension NativeDisplayClient {
    func applyWorkspace(_ scope: DisplayWorkspaceScope) throws {
        try applyWorkspace(scope, rememberedLayouts: [:])
    }

    func applyWorkspace(
        _ scope: DisplayWorkspaceScope,
        rememberedLayouts: [String: RememberedDisplayLayout]
    ) throws {
        if scope == .builtInOnly {
            try applySingleWorkspaceDisplay(try builtInDisplayIDIncludingSwitchedOff())
            settleAfterDisplayConfiguration()
            return
        }

        var onlineDisplays = try onlineDisplayIDs()
        // "All displays" includes monitors switched off in software, which
        // macOS lists as offline; every other scope needs the built-in panel.
        if try switchOnSwitchedOffDisplays(
            onlineDisplays: onlineDisplays,
            matching: { scope == .all || $0.hardwareIdentity.isBuiltIn }
        ) {
            onlineDisplays = try onlineDisplayIDs()
        }

        let builtInID = builtInDisplayID(in: onlineDisplays)
        guard onlineDisplays.contains(builtInID) else {
            throw NativeDisplayError.missingDisplay(builtInID)
        }

        if scope == .all,
           let layout = rememberedLayout(for: onlineDisplays, rememberedLayouts: rememberedLayouts) {
            try applyRememberedDisplayLayout(layout, onlineDisplays: onlineDisplays)
            settleAfterDisplayConfiguration()
            return
        }

        let externalTargets = externalDisplayTargets()
        let activeExternalDisplayIDs = activeExternalDisplayIDs(
            for: scope,
            onlineDisplays: onlineDisplays,
            knownTargets: externalTargets
        )

        try applyActiveExternalDisplayIDs(activeExternalDisplayIDs, onlineDisplays: onlineDisplays)
        settleAfterDisplayConfiguration()
    }

    func applyDisplaySelection(_ selection: DisplaySelection) throws {
        var onlineDisplays = try onlineDisplayIDs()
        // Every display set keeps the built-in panel as a workspace.
        if try switchOnSwitchedOffDisplays(onlineDisplays: onlineDisplays, matching: \.hardwareIdentity.isBuiltIn) {
            onlineDisplays = try onlineDisplayIDs()
        }
        let activeExternalDisplayIDs = activeExternalDisplayIDs(
            for: selection,
            onlineDisplays: onlineDisplays
        )

        try applyActiveExternalDisplayIDs(activeExternalDisplayIDs, onlineDisplays: onlineDisplays)
        settleAfterDisplayConfiguration()
    }

    func applyActiveExternalDisplayIDs(
        _ activeExternalDisplayIDs: Set<CGDirectDisplayID>,
        onlineDisplays: [CGDirectDisplayID]
    ) throws {
        let builtInID = builtInDisplayID(in: onlineDisplays)
        guard onlineDisplays.contains(builtInID) else {
            throw NativeDisplayError.missingDisplay(builtInID)
        }

        let expectedWorkspaceDisplayIDs = activeExternalDisplayIDs.union([builtInID])
        // A confirmed, unchanged laptop-only target needs no private display write.
        if activeExternalDisplayIDs.isEmpty, onlineDisplays == [builtInID], CGDisplayIsBuiltin(builtInID) != 0,
           try displayConvergenceState(onlineDisplays: onlineDisplays).matches(expectedActiveDisplayIDs: expectedWorkspaceDisplayIDs),
           CGDisplayBounds(builtInID).origin == .zero {
            return
        }
        try applyUntilDisplayConfigurationConverges(
            expectedWorkspaceDisplayIDs: expectedWorkspaceDisplayIDs,
            onlineDisplays: onlineDisplays,
            operation: "display plan",
            additionalValidation: {
                try snapshot().hasNonOverlappingWorkspaceFrames
            }
        ) {
            // A display switched off by an earlier attempt is offline now and
            // must not be addressed again.
            let stillOnline = Set(try onlineDisplayIDs())
            try applyActiveExternalDisplayIDsOnce(
                activeExternalDisplayIDs,
                builtInID: builtInID,
                onlineDisplays: onlineDisplays.filter(stillOnline.contains)
            )
        }
    }

    private func applyActiveExternalDisplayIDsOnce(
        _ activeExternalDisplayIDs: Set<CGDirectDisplayID>,
        builtInID: CGDirectDisplayID,
        onlineDisplays: [CGDirectDisplayID]
    ) throws {
        try prepareDisplaysForIndependentConfiguration(onlineDisplays)

        var config: CGDisplayConfigRef?
        var error = CGBeginDisplayConfiguration(&config)
        guard error == .success, let config else {
            throw NativeDisplayError.configurationFailed(error)
        }

        do {
            let plan = NativeDisplayApplyPlanner.plan(
                onlineDisplays: onlineDisplays,
                builtInID: builtInID,
                activeExternalDisplayIDs: activeExternalDisplayIDs,
                widthForDisplay: { displayID in
                    CGDisplayBounds(displayID).width
                }
            )

            DisplayPilotLog.display.info(
                "Apply display plan started: online=\(onlineDisplays.count, privacy: .public) activeExternalTarget=\(activeExternalDisplayIDs.count, privacy: .public)"
            )

            for item in plan where item.isEnabled {
                try configureDisplayEnabled(item.displayID, isEnabled: true, in: config)
                try unmirrorDisplay(item.displayID, in: config)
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

            for item in plan where !item.isEnabled {
                try unmirrorDisplay(item.displayID, in: config)
                try configureDisplayEnabled(item.displayID, isEnabled: false, in: config)
            }

            error = CGCompleteDisplayConfiguration(config, .permanently)
            guard error == .success else {
                throw NativeDisplayError.configurationFailed(error)
            }
            DisplayPilotLog.display.info("Apply display plan completed")
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
    }

    func settleAfterDisplayConfiguration() {
        Thread.sleep(forTimeInterval: 0.35)
    }

    func unmirrorDisplay(
        _ displayID: CGDirectDisplayID,
        in config: CGDisplayConfigRef
    ) throws {
        let error = CGConfigureDisplayMirrorOfDisplay(config, displayID, kCGNullDirectDisplay)
        guard error == .success else {
            throw NativeDisplayError.configurationFailed(error)
        }
    }

    func configureDisplay(
        _ target: DisplayTarget,
        in config: CGDisplayConfigRef
    ) throws {
        if let mode = displayMode(for: target) {
            let modeError = CGConfigureDisplayWithDisplayMode(config, target.id, mode, nil)
            guard modeError == .success else {
                throw NativeDisplayError.configurationFailed(modeError)
            }
        }

        let originError = CGConfigureDisplayOrigin(
            config,
            target.id,
            Int32(target.origin.x),
            Int32(target.origin.y)
        )
        guard originError == .success else {
            throw NativeDisplayError.configurationFailed(originError)
        }
    }

    func displayMode(for target: DisplayTarget) -> CGDisplayMode? {
        guard let width = target.width,
              let height = target.height
        else {
            return nil
        }

        guard let modes = CGDisplayCopyAllDisplayModes(target.id, nil) as? [CGDisplayMode] else {
            return nil
        }

        let exactRefreshMatch = modes.first { mode in
            mode.width == width &&
            mode.height == height &&
            target.refreshRate.map { abs(mode.refreshRate - $0) < 0.5 } ?? true
        }

        if let exactRefreshMatch {
            return exactRefreshMatch
        }

        return modes.first { mode in
            mode.width == width && mode.height == height
        }
    }

}
