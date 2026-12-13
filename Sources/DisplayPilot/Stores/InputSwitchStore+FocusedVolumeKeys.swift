import Foundation

extension InputSwitchStore {
    func focusedVolumeKeyHandling(
        command: VolumeKeyCommand,
        for display: DimmableDisplay?,
        hardwareStore: DisplayHardwareStore?
    ) -> FocusedVolumeKeyHandling {
        guard !isSessionSecuritySuspended else { return .passThrough }
        guard let display else {
            setFocusedVolumeError(L10n.string("volume.focusedDisplayMissing", "Kein Monitor unter dem Cursor erkannt."))
            return .passThrough
        }

        guard !display.isBuiltIn else {
            setFocusedVolumeError(nil)
            return .passThrough
        }

        guard let hardwareStore else {
            setFocusedVolumeError(L10n.string("volume.focusedHardwareMissing", "Hardware-Status ist noch nicht bereit."))
            return .passThrough
        }

        let control = volumeControl(for: display, ddcControls: hardwareStore.ddcControls(for: display))
        switch control.backend {
        case .system:
            setFocusedVolumeError(nil)
            return .passThrough
        case .webOS:
            setFocusedVolumeError(nil)
            return .intercept
        case .ddc where command != .mute:
            setFocusedVolumeError(nil)
            return .intercept
        case .ddc:
            setFocusedVolumeError(L10n.format(
                "volume.focusedDisplayNoMute",
                "%@ unterstützt Stummschalten nicht über das aktive Hardware-Backend.",
                display.name
            ))
            return .passThrough
        case .unavailable:
            setFocusedVolumeError(L10n.format(
                "volume.focusedDisplayNoHardware",
                "%@ hat keine bestätigte Hardware-Lautstärke. Die macOS-Taste wird nicht blockiert.",
                display.name
            ))
            return .passThrough
        }
    }

    @discardableResult
    func adjustFocusedDisplayVolume(
        command: VolumeKeyCommand,
        for display: DimmableDisplay,
        hardwareStore: DisplayHardwareStore?
    ) -> Bool {
        guard !isSessionSecuritySuspended,
              focusedVolumeKeyHandling(command: command, for: display, hardwareStore: hardwareStore) == .intercept,
              let hardwareStore
        else {
            return false
        }

        let control = volumeControl(for: display, ddcControls: hardwareStore.ddcControls(for: display))
        switch control.backend {
        case .system:
            return false
        case .webOS(let value, _):
            return applyFocusedWebOSVolume(command, currentVolume: value ?? lgVolume)
        case .ddc(let state):
            guard let delta = command.delta else {
                return false
            }

            let nextValue = min(max(state.normalizedValue + delta, 0), 1)
            hardwareStore.setDDCControl(.audioVolume, normalizedValue: nextValue, for: display)
            setFocusedVolumeError(nil)
            return true
        case .unavailable:
            return false
        }
    }

    func setFocusedVolumeError(_ message: String?) {
        if focusedVolumeError != message {
            focusedVolumeError = message
        }
    }

    private func applyFocusedWebOSVolume(_ command: VolumeKeyCommand, currentVolume: Double?) -> Bool {
        switch command {
        case .up, .down:
            guard let delta = command.delta else {
                return false
            }

            setLGVolume(min(max((currentVolume ?? 0.5) + delta, 0), 1))
        case .mute:
            setLGMuted(!(lgMuted ?? false))
        }

        setFocusedVolumeError(nil)
        return true
    }
}

enum FocusedVolumeKeyHandling: Equatable {
    case intercept
    case passThrough
}
