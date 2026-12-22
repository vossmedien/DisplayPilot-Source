import Foundation

/// What happens to an app's sound, as the mixer shows it.
enum AppOutputState: Equatable, Sendable {
    /// Follows the macOS output.
    case system
    case chosen(String)
    /// The chosen device is gone; the app plays on the system output.
    case missing(String)
    /// The chosen device could not start; the app plays on the system output.
    case failed(String)
    /// Playing on several devices wins until it ends.
    case paused(String)
}

extension AppVolumeStore {
    /// Sends the app to `device`, or back to the macOS output with nil.
    func setOutput(_ device: AudioOutputDevice?, for bundleIdentifier: String, name: String) {
        update(bundleIdentifier, name: name) {
            $0.outputDeviceUID = device?.uid
            $0.outputDeviceName = device?.name
        }
    }

    func outputState(for entry: AppVolumeEntry) -> AppOutputState {
        guard let uid = entry.outputDeviceUID else { return .system }
        let device = outputDevices?.first { $0.uid == uid }
        let name = device?.name ?? entry.outputDeviceName ?? uid
        if isOutputPaused { return .paused(name) }
        if outputDevices != nil, device == nil { return .missing(name) }
        return failedOutputDeviceUIDs.contains(uid) ? .failed(name) : .chosen(name)
    }

    func routerDidChange() {
        let paused = router.mode == .multiOutput
        if paused != isOutputPaused { isOutputPaused = paused }
        if router.failedDeviceUIDs != failedOutputDeviceUIDs { failedOutputDeviceUIDs = router.failedDeviceUIDs }
        let failed = router.failedSourceIDs
        let unavailable = Set(router.apps.map(\.bundleIdentifier).filter {
            failed.contains(AudioRouter.appSourceID($0))
        })
        if unavailable != unavailableBundleIdentifiers { unavailableBundleIdentifiers = unavailable }
        refreshOutputDevices()
    }

    /// Reading the devices blocks on the HAL, so it happens off the main actor.
    func refreshOutputDevices() {
        guard outputDevicesTask == nil else { return }
        outputDevicesTask = Task { @MainActor [weak self] in
            let devices = await Task.detached(priority: .userInitiated) {
                MultiOutputAudioService.connectedOutputDevices()
            }.value
            guard let self else { return }
            outputDevicesTask = nil
            if devices != outputDevices { outputDevices = devices }
        }
    }
}
