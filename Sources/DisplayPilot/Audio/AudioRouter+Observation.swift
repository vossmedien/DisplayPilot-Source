import AppKit
import CoreAudio
import Foundation

/// While apps have their own level or output, follow the hardware: default
/// output, connected devices, sample rates and wake from sleep. Playing on
/// several devices watches its own devices (`MultiOutputAudioStore`).
extension AudioRouter {
    private static let observedSystemSelectors = [
        kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices
    ]

    func observeHardware(sinkDeviceIDs: [AudioObjectID]) {
        let observes = multiOutput == nil && !apps.isEmpty
        observeSystem(observes)
        observeRates(observes ? Set(sinkDeviceIDs) : [])
    }

    /// Acts at once and again shortly after: devices publish streams and taps
    /// take on their new format with a delay.
    private func hardwareDidChange() {
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            _ = try? await self?.reconcile()
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            _ = try? await self?.reconcile()
        }
    }

    private func listener() -> AudioObjectPropertyListenerBlock {
        { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.hardwareDidChange() }
        }
    }

    /// The devices apps can play on. Reader devices of our own taps are left
    /// out: building one changes the device list too, and reacting to that
    /// would retry a tap that keeps failing without end.
    struct HardwareState: Equatable, Sendable {
        var defaultUID: String?
        var deviceIDs: [String: AudioObjectID]

        init(defaultUID: String?, devices: [AudioOutputDevice]) {
            self.defaultUID = defaultUID
            deviceIDs = Dictionary(devices.map { ($0.uid, $0.objectID) }, uniquingKeysWith: { first, _ in first })
        }
    }

    private func systemListener() -> AudioObjectPropertyListenerBlock {
        { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let state = await run {
                    HardwareState(
                        defaultUID: MultiOutputAudioService.defaultOutputUID(),
                        devices: MultiOutputAudioService.connectedOutputDevices()
                    )
                }
                guard systemObserver != nil, state != hardwareState else { return }
                hardwareState = state
                hardwareDidChange()
            }
        }
    }

    private func observeSystem(_ observes: Bool) {
        let system = AudioObjectID(kAudioObjectSystemObject)
        if observes, systemObserver == nil {
            let block = systemListener()
            for selector in Self.observedSystemSelectors {
                var address = MultiOutputAudioService.globalAddress(selector)
                AudioObjectAddPropertyListenerBlock(system, &address, .main, block)
            }
            systemObserver = block
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.hardwareDidChange() }
            }
        } else if !observes, let block = systemObserver {
            for selector in Self.observedSystemSelectors {
                var address = MultiOutputAudioService.globalAddress(selector)
                AudioObjectRemovePropertyListenerBlock(system, &address, .main, block)
            }
            systemObserver = nil
            hardwareState = nil
            wakeObserver.map(NSWorkspace.shared.notificationCenter.removeObserver)
            wakeObserver = nil
        }
    }

    private func observeRates(_ deviceIDs: Set<AudioObjectID>) {
        var address = MultiOutputAudioService.globalAddress(kAudioDevicePropertyNominalSampleRate)
        for (deviceID, block) in rateObservers where !deviceIDs.contains(deviceID) {
            AudioObjectRemovePropertyListenerBlock(deviceID, &address, .main, block)
            rateObservers[deviceID] = nil
        }
        for deviceID in deviceIDs where rateObservers[deviceID] == nil {
            let block = listener()
            if AudioObjectAddPropertyListenerBlock(deviceID, &address, .main, block) == noErr {
                rateObservers[deviceID] = block
            }
        }
    }
}
