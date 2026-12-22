import Foundation

extension DimmingStore {
    func setVisualBrightness(_ brightness: Double, for displayID: UInt32) {
        guard hasDisplayControlAccess else { return }
        let clamped = min(max(brightness, 0.0), 1.0)
        let previous = visualBrightness(for: displayID)
        visualBrightnessByDisplayID[displayID] = clamped
        settingsStore.setVisualBrightness(clamped, forDisplayID: displayID)
        service.applyVisualBrightness(clamped, to: displayID)
        recordBrightnessChange(previous: previous, next: clamped)
    }

    func recordBrightnessChange(previous: Double, next: Double) {
        if previous != next {
            brightnessUpdateSerial &+= 1
        }
    }

    func resetAll() {
        guard hasDisplayControlAccess else { return }
        for display in displays {
            setBrightness(1.0, for: display.id)
        }
    }

    func suspendForFeatureAccess() {
        isFeatureRuntimeSuspended = true
        brightnessRequestIDByDisplayID.removeAll()
        brightnessKeyTargetByDisplayID.removeAll()
        restorePendingVisualBrightnessValues()
        focusedDisplayID = nil
        setFocusedBrightnessError(nil)
        for display in displays {
            service.applyVisualBrightness(1.0, to: display.id)
        }
        service.restoreCursorVisibility()
    }

    func resumeAfterFeatureAccess() {
        isFeatureRuntimeSuspended = false
        guard hasDisplayControlAccess else { return }
        refreshDisplays()
    }

    func beginSessionSecuritySuspension() {
        isSessionSecuritySuspended = true
        suspendForFeatureAccess()
    }

    func resumeAfterSessionSecurity() {
        isSessionSecuritySuspended = false
        isFeatureRuntimeSuspended = false
    }

    func finishWorkspaceRecovery() {
        guard !hasStandardDisplayControlAccess else { return }
        suspendForFeatureAccess()
    }

    func restoreCursorVisibility() {
        service.restoreCursorVisibility()
    }

    func restorePendingVisualBrightnessValues() {
        for controlID in Array(pendingVisualBrightnessRollbackByControlID.keys) {
            restorePendingVisualBrightnessValue(controlID: controlID)
        }
    }

    func restorePendingVisualBrightnessValue(controlID: String) {
        restorePendingVisualBrightnessValue(controlID: controlID, ownedBy: nil)
    }

    func restorePendingVisualBrightnessValue(
        controlID: String,
        ownedBy requestID: UUID?
    ) {
        guard let rollback = pendingVisualBrightnessRollbackByControlID[controlID],
              requestID == nil || rollback.requestID == requestID
        else { return }
        pendingVisualBrightnessRollbackByControlID.removeValue(forKey: controlID)
        visualBrightnessByDisplayID[rollback.displayID] = rollback.value
        settingsStore.setVisualBrightness(rollback.value, forDisplayID: rollback.displayID)
    }

    func removePendingVisualBrightnessRollback(
        controlID: String,
        ownedBy requestID: UUID
    ) {
        guard pendingVisualBrightnessRollbackByControlID[controlID]?.requestID == requestID else {
            return
        }
        pendingVisualBrightnessRollbackByControlID.removeValue(forKey: controlID)
    }

    func reloadFromSettings() {
        visualBrightnessByDisplayID.removeAll()
        followsFocusedDisplayForBrightnessKeys = settingsStore.settings.followsFocusedDisplayForBrightnessKeys
        refreshDisplays()
    }

    func visualBrightnessForOverlay(_ display: DimmableDisplay) -> Double {
        if suppressesVisualOverlaysForUIQA || !hasDisplayControlAccess { return 1.0 }
        if DisplayHardwareStore.supportsNativeBrightness(for: display) {
            return Self.cursorShieldBrightness(for: hardwareStore.nativeBrightness(for: display))
        }

        let control = brightnessControl(for: display)
        return control.usesHardware
            ? Self.cursorShieldBrightness(for: control.value)
            : visualBrightness(for: display.id)
    }
}
