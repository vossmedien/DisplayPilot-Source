import Foundation

extension AppVolumeStore {
    /// Live levels are read only while a mixer view is visible.
    func beginMetering() {
        meteringClients += 1
        monitor.scheduleRefresh(immediately: true)
        refreshOutputDevices()
        guard meteringTask == nil else { return }
        meteringTask = Task { @MainActor [weak self] in
            var sourceRefreshTicks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(66))
                guard let self, !Task.isCancelled else { return }
                // HAL output-state listeners can register successfully without
                // delivering playback changes. Refresh while the mixer is
                // visible, using its existing task; never poll hidden mixers.
                sourceRefreshTicks += 1
                if sourceRefreshTicks >= 5 {
                    sourceRefreshTicks = 0
                    monitor.scheduleRefresh(immediately: true)
                    refreshOutputDevices()
                }
                let measured = await router.takeSourcePeaks()
                var next: [String: Float] = [:]
                for source in sources {
                    let raw = measured[AudioRouter.appSourceID(source.bundleIdentifier)]
                    let previous = peaks[source.bundleIdentifier] ?? 0
                    // Tapped apps show their real level after the app gain; other
                    // playing apps show activity without a measured level.
                    let shown: Float = if let raw {
                        min(raw * (isMuted(source.bundleIdentifier) ? 0 : AppVolumeLevel.gain(for: level(for: source.bundleIdentifier))), 1)
                    } else {
                        source.isPlaying ? -1 : 0
                    }
                    // Fall back smoothly instead of flickering.
                    next[source.bundleIdentifier] = shown < 0 ? -1 : max(shown, previous * 0.8)
                }
                if next != peaks { peaks = next }
            }
        }
    }

    /// Another app that also scales app volumes through its own audio driver.
    static func installedThirdPartyMixer() -> String? {
        MultiOutputAudioService.deviceID(forUID: "BGMDevice") != nil ? "Background Music" : nil
    }

    func endMetering() {
        meteringClients = max(meteringClients - 1, 0)
        guard meteringClients == 0 else { return }
        meteringTask?.cancel()
        meteringTask = nil
        peaks = [:]
    }
}
