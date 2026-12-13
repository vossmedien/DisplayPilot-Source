import Foundation

@MainActor
extension DimmingStore {
    func refreshFocusedDisplay() {
        guard hasDisplayControlAccess else {
            focusedDisplayID = nil
            return
        }
        guard let displayID = cursorDisplayResolver.displayIDUnderCursor(),
              displays.contains(where: { $0.id == displayID })
        else {
            if focusedDisplayID != nil {
                focusedDisplayID = nil
            }
            return
        }

        if focusedDisplayID != displayID {
            focusedDisplayID = displayID
        }
    }

    @discardableResult
    func adjustFocusedDisplayBrightness(direction: BrightnessKeyDirection) -> Bool {
        guard hasDisplayControlAccess else { return false }
        switch focusedBrightnessKeyHandling() {
        case .intercept(let displayID):
            return adjustDisplayBrightness(direction: direction, for: displayID)
        case .passThrough:
            return false
        }
    }

    @discardableResult
    func adjustDisplayBrightness(direction: BrightnessKeyDirection, for displayID: UInt32) -> Bool {
        guard hasDisplayControlAccess,
              let display = displays.first(where: { $0.id == displayID }),
              !display.isBuiltIn
        else {
            return false
        }

        let delta = direction == .up ? brightnessKeyStep : -brightnessKeyStep
        let baseBrightness = brightnessKeyTargetByDisplayID[displayID] ?? brightness(for: displayID)
        let targetBrightness = min(max(baseBrightness + delta, 0), 1)
        let usesDDC: Bool
        if case .ddc = brightnessControl(for: display).backend {
            usesDDC = true
        } else {
            usesDDC = false
        }
        setBrightnessByUser(targetBrightness, for: display)
        if usesDDC {
            brightnessKeyTargetByDisplayID[displayID] = targetBrightness
        }
        setFocusedBrightnessError(nil)
        return true
    }

    func focusedBrightnessKeyHandling() -> FocusedBrightnessKeyHandling {
        guard hasDisplayControlAccess else {
            setFocusedBrightnessError(nil)
            return .passThrough
        }
        if displays.isEmpty {
            refreshDisplays()
        } else {
            refreshFocusedDisplay()
        }

        guard let displayID = focusedDisplayID,
              let display = displays.first(where: { $0.id == displayID })
        else {
            focusedBrightnessError = L10n.string(
                "brightness.focusedDisplayMissing",
                "Kein Monitor unter dem Cursor erkannt."
            )
            return .passThrough
        }

        guard !display.isBuiltIn else {
            setFocusedBrightnessError(nil)
            return .passThrough
        }

        setFocusedBrightnessError(nil)
        return .intercept(displayID: display.id)
    }

    func refreshBrightnessAfterSystemKey(isCurrent: @escaping @MainActor () -> Bool = { true }) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self, isCurrent() else {
                return
            }

            guard hasDisplayControlAccess else { return }

            hardwareStore.refreshNativeBrightness(for: displays)
            brightnessUpdateSerial &+= 1
            onSystemBrightnessChanged?()
        }
    }

    func setFocusedBrightnessError(_ message: String?) {
        if focusedBrightnessError != message {
            focusedBrightnessError = message
        }
    }
}

enum FocusedBrightnessKeyHandling: Equatable {
    case intercept(displayID: UInt32)
    case passThrough
}
