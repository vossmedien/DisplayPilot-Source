import Foundation

extension DimmingStore {
    /// A slider or key change by the user; adaptive sync learns from it instead of undoing it.
    func setBrightnessByUser(_ brightness: Double, for display: DimmableDisplay) {
        onManualBrightnessChanged?(brightness, display)
        setBrightness(brightness, for: display.id)
    }

    func setBrightness(_ brightness: Double, for displayID: UInt32) {
        guard hasDisplayControlAccess else { return }
        let clamped = min(max(brightness, 0.0), 1.0)
        brightnessKeyTargetByDisplayID.removeValue(forKey: displayID)
        let previous = self.brightness(for: displayID)

        if let display = displays.first(where: { $0.id == displayID }),
           case .ddc = brightnessControl(for: display).backend {
            Task { @MainActor [weak self] in
                _ = await self?.setBrightnessAwaitingHardwareWrite(clamped, for: displayID)
            }
            return
        }

        if let display = displays.first(where: { $0.id == displayID }) {
            let requestID = UUID()
            brightnessRequestIDByDisplayID[displayID] = requestID
            captureVisualBrightnessRollback(
                for: display,
                requestID: requestID,
                awaitsCompletion: false
            )
            if setHardwareBrightness(clamped, for: display) {
                visualBrightnessByDisplayID.removeValue(forKey: displayID)
                settingsStore.clearVisualBrightness(forDisplayID: displayID)
                service.applyVisualBrightness(Self.cursorShieldBrightness(for: clamped), to: displayID)
                recordBrightnessChange(previous: previous, next: clamped)
                return
            }
            brightnessRequestIDByDisplayID.removeValue(forKey: displayID)
            removePendingVisualBrightnessRollback(
                controlID: DisplayHardwareStore.nativeBrightnessControlID(display: display),
                ownedBy: requestID
            )
        }

        visualBrightnessByDisplayID[displayID] = clamped
        settingsStore.setVisualBrightness(clamped, forDisplayID: displayID)
        service.applyVisualBrightness(clamped, to: displayID)
        recordBrightnessChange(previous: previous, next: clamped)
    }

    @discardableResult
    func setBrightnessAwaitingHardwareWrite(_ brightness: Double, for displayID: UInt32) async -> Bool {
        guard hasDisplayControlAccess else { return false }
        let clamped = min(max(brightness, 0.0), 1.0)
        guard let display = displays.first(where: { $0.id == displayID }) else {
            setBrightness(clamped, for: displayID)
            return true
        }
        let control = brightnessControl(for: display)
        if case .native = control.backend {
            return await setNativeBrightnessAwaitingHardwareWrite(
                clamped,
                for: display,
                previous: self.brightness(for: displayID)
            )
        }
        guard case .ddc = control.backend else {
            setBrightness(clamped, for: displayID)
            return true
        }

        let requestID = UUID()
        brightnessRequestIDByDisplayID[displayID] = requestID
        let previous = self.brightness(for: displayID)
        service.applyVisualBrightness(1.0, to: displayID)
        let hardwareWriteConfirmed = await hardwareStore.setDDCControlAwaitingWrite(
            .brightness,
            normalizedValue: clamped,
            for: display
        )
        guard hasDisplayControlAccess,
              !Task.isCancelled,
              brightnessRequestIDByDisplayID[displayID] == requestID
        else {
            if brightnessRequestIDByDisplayID[displayID] == requestID {
                brightnessRequestIDByDisplayID.removeValue(forKey: displayID)
                service.applyVisualBrightness(
                    hasDisplayControlAccess ? visualBrightnessForOverlay(display) : 1.0,
                    to: displayID
                )
            }
            return false
        }
        brightnessRequestIDByDisplayID.removeValue(forKey: displayID)
        if brightnessKeyTargetByDisplayID[displayID].map({ abs($0 - clamped) < 0.0001 }) == true {
            brightnessKeyTargetByDisplayID.removeValue(forKey: displayID)
        }
        if !hardwareWriteConfirmed {
            guard hasStandardDisplayControlAccess else {
                service.applyVisualBrightness(visualBrightnessForOverlay(display), to: displayID)
                return false
            }
            visualBrightnessByDisplayID[displayID] = clamped
            settingsStore.setVisualBrightness(clamped, forDisplayID: displayID)
            service.applyVisualBrightness(clamped, to: displayID)
        } else {
            if hasStandardDisplayControlAccess {
                visualBrightnessByDisplayID.removeValue(forKey: displayID)
                settingsStore.clearVisualBrightness(forDisplayID: displayID)
            }
            service.applyVisualBrightness(Self.cursorShieldBrightness(for: clamped), to: displayID)
        }
        recordBrightnessChange(previous: previous, next: clamped)
        if hardwareWriteConfirmed {
            return true
        }
        if case .software = brightnessControl(for: display).backend {
            return true
        }
        return false
    }

    private func setNativeBrightnessAwaitingHardwareWrite(
        _ brightness: Double,
        for display: DimmableDisplay,
        previous: Double
    ) async -> Bool {
        let displayID = display.id
        let controlID = DisplayHardwareStore.nativeBrightnessControlID(display: display)
        let requestID = UUID()
        brightnessRequestIDByDisplayID[displayID] = requestID
        captureVisualBrightnessRollback(
            for: display,
            requestID: requestID,
            awaitsCompletion: true
        )
        service.applyVisualBrightness(1.0, to: displayID)
        let confirmed = await hardwareStore.setNativeBrightnessAwaitingWrite(
            brightness,
            for: display
        )
        guard hasDisplayControlAccess,
              !Task.isCancelled,
              brightnessRequestIDByDisplayID[displayID] == requestID
        else {
            if brightnessRequestIDByDisplayID[displayID] == requestID {
                brightnessRequestIDByDisplayID.removeValue(forKey: displayID)
                restorePendingVisualBrightnessValue(
                    controlID: controlID,
                    ownedBy: requestID
                )
                service.applyVisualBrightness(
                    hasDisplayControlAccess ? visualBrightnessForOverlay(display) : 1.0,
                    to: displayID
                )
            }
            return false
        }
        brightnessRequestIDByDisplayID.removeValue(forKey: displayID)
        guard confirmed else {
            restorePendingVisualBrightnessValue(
                controlID: controlID,
                ownedBy: requestID
            )
            service.applyVisualBrightness(visualBrightnessForOverlay(display), to: displayID)
            return false
        }

        removePendingVisualBrightnessRollback(controlID: controlID, ownedBy: requestID)
        if hasStandardDisplayControlAccess {
            visualBrightnessByDisplayID.removeValue(forKey: displayID)
            settingsStore.clearVisualBrightness(forDisplayID: displayID)
        }
        service.applyVisualBrightness(visualBrightnessForOverlay(display), to: displayID)
        recordBrightnessChange(previous: previous, next: brightness)
        return true
    }

    private func captureVisualBrightnessRollback(
        for display: DimmableDisplay,
        requestID: UUID,
        awaitsCompletion: Bool
    ) {
        let controlID = DisplayHardwareStore.nativeBrightnessControlID(display: display)
        if let existing = pendingVisualBrightnessRollbackByControlID[controlID] {
            pendingVisualBrightnessRollbackByControlID[controlID] = DimmingVisualBrightnessRollback(
                displayID: existing.displayID,
                value: existing.value,
                requestID: requestID,
                awaitsCompletion: awaitsCompletion
            )
            return
        }
        guard let value = settingsStore.settings.visualBrightnessByDisplayID[String(display.id)] else {
            return
        }
        pendingVisualBrightnessRollbackByControlID[controlID] = DimmingVisualBrightnessRollback(
            displayID: display.id,
            value: value,
            requestID: requestID,
            awaitsCompletion: awaitsCompletion
        )
    }
}
