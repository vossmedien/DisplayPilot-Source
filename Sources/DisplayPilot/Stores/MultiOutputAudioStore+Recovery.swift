import Foundation

extension MultiOutputAudioStore {
    /// A volume below this was set by the user after it had been raised to 100 %.
    nonisolated static let raisedVolumeThreshold = 0.98

    var hasPendingRestore: Bool {
        !state.previousHardwareVolumeByUID.isEmpty || !state.unmutedUIDs.isEmpty
            || !state.previousExternalVolumeByUID.isEmpty
    }

    /// Unmutes and raises `uids`. Saved before playback starts, so a crash
    /// while starting still leaves something to restore.
    func raiseLevels(uids: [String]) async {
        let hardware = hardware
        let prepared = await Task.detached(priority: .userInitiated) {
            let unmuted = hardware.setMuted(false, uids: uids)
            return (unmuted: unmuted, volumes: Self.equalizeHardwareVolumes(uids: uids, hardware: hardware))
        }.value
        updateState { state in
            state.unmutedUIDs = Array(Set(state.unmutedUIDs + prepared.unmuted)).sorted()
            for (uid, volume) in prepared.volumes
            // A restore left over from an interrupted session wins over the
            // 100 % that session itself set, not over a later user change.
            where state.previousHardwareVolumeByUID[uid] == nil || volume < Self.raisedVolumeThreshold {
                state.previousHardwareVolumeByUID[uid] = volume
            }
        }
    }

    /// Puts back what playing together changed. Entries of absent devices stay
    /// until they return.
    func restorePendingLevels() async {
        let volumes = state.previousHardwareVolumeByUID
        let unmuted = state.unmutedUIDs
        guard !volumes.isEmpty || !unmuted.isEmpty else { return }
        let hardware = hardware
        let resolved = await Task.detached(priority: .userInitiated) {
            Self.restoreLevels(volumes: volumes, unmuted: unmuted, hardware: hardware)
        }.value
        updateState { state in
            for uid in resolved.volumes { state.previousHardwareVolumeByUID[uid] = nil }
            state.unmutedUIDs.removeAll { resolved.unmuted.contains($0) }
        }
    }

    nonisolated static func restoreLevels(
        volumes: [String: Double], unmuted: [String], hardware: any AudioOutputLevelControlling
    ) -> (volumes: Set<String>, unmuted: Set<String>) {
        let present = Set(volumes.keys).union(unmuted).filter { hardware.isPresent(uid: $0) }
        let changedByUser = present.filter { uid in
            volumes[uid] != nil && (hardware.volume(uid: uid).map { $0 < raisedVolumeThreshold } ?? false)
        }
        // Mute before lowering or raising anything, so nothing is heard in between.
        hardware.setMuted(true, uids: unmuted.filter { present.contains($0) && !changedByUser.contains($0) })
        var restored: Set<String> = []
        for (uid, volume) in volumes where present.contains(uid) {
            if changedByUser.contains(uid) || hardware.setVolume(volume, uid: uid) { restored.insert(uid) }
        }
        return (restored, Set(unmuted).intersection(present))
    }

    /// Takes over a fresh device list: follows connects and disconnects while
    /// playing, and otherwise restores what an earlier run or an absent device
    /// left behind.
    func apply(devices: [AudioOutputDevice]) async {
        self.devices = devices
        if isActive {
            await reconcileActiveDevices()
        } else if hasPendingRestore, !isWorking, !isCalibrating, !isTerminating {
            isWorking = true
            await restorePendingLevels()
            await restoreExternalVolumes()
            isWorking = false
        }
    }

    /// Restarts the engine when a selected device left or came back under a
    /// new ID; without that, tapped apps stay muted with nowhere to play.
    func reconcileActiveDevices() async {
        guard isActive, !isWorking, !isCalibrating, !isTerminating else { return }
        let selected = selectedConnectedDevices
        let current = Self.identities(of: selected)
        guard current != activeDevices else { return }
        guard selected.count >= 2 else {
            await stopPlayback()
            return
        }
        isWorking = true
        await raiseLevels(uids: selected.filter { activeDevices[$0.uid] != $0.objectID }.map(\.uid))
        do {
            _ = try await routing.startMultiOutput(plan(for: selected), forceRestart: true)
            activeDevices = current
            isWorking = false
        } catch {
            isWorking = false
            await stopPlayback()
            lastError = error.localizedDescription
            return
        }
        // The list may have changed again while the engine restarted.
        await reconcileActiveDevices()
    }

    /// Quitting ends the taps with the process; hardware levels would stay raised.
    func prepareForTermination() async {
        isTerminating = true
        let calibration = calibrationTask
        calibration?.cancel()
        await restorePendingLevels()
        await calibration?.value
        await restoreExternalVolumes()
    }

    static func identities(of devices: [AudioOutputDevice]) -> [String: UInt32] {
        Dictionary(devices.map { ($0.uid, $0.objectID) }, uniquingKeysWith: { first, _ in first })
    }
}
