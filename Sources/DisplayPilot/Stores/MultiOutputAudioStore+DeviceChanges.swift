import CoreAudio
import Foundation

extension MultiOutputAudioStore {
    /// Refreshes the output list whenever CoreAudio adds or removes a device,
    /// so a Bluetooth speaker or display connected later appears without
    /// reopening the popover. Bursts of notifications are coalesced.
    func observeDeviceChanges() {
        guard deviceChangeListener == nil else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.scheduleDeviceRefresh() }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            .main,
            listener
        )
        if status == noErr { deviceChangeListener = listener }
    }

    private func scheduleDeviceRefresh() {
        deviceRefreshTask?.cancel()
        deviceRefreshTask = Task { @MainActor [weak self] in
            // Bluetooth outputs publish their streams shortly after appearing.
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled else { return }
            refresh()
            deviceRefreshTask = nil
        }
    }
}
