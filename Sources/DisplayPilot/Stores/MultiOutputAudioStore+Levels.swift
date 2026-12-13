import Foundation

extension MultiOutputAudioStore {
    func channelRole(for uid: String) -> AudioChannelRole {
        state.channelRoleByUID[uid] ?? .stereo
    }

    func setChannelRole(_ role: AudioChannelRole, uid: String) {
        updateState { $0.channelRoleByUID[uid] = role == .stereo ? nil : role }
        applyOutputs()
    }

    /// While calibrating, the shared level never drops below the test tone's
    /// boost limit, so a muted or nearly silent level cannot hide the tone.
    func applyMasterGain() {
        let gain = state.isMasterMuted ? 0 : Self.perceptualGain(forLevel: state.masterGain)
        router.setMultiOutputMasterGain(isCalibrating ? max(gain, TestToneInjection.minimumMasterGain) : gain)
    }

    /// The volume keys move a perceptual level; the engine applies its square,
    /// which follows loudness closely enough that every key press sounds like
    /// the same step on every device.
    static func perceptualGain(forLevel level: Double) -> Float {
        let clamped = min(max(level, 0), 1)
        return Float(clamped * clamped)
    }

    /// Raises every playing device to full hardware volume so the shared level
    /// alone decides loudness, and returns the previous volumes to restore.
    nonisolated static func equalizeHardwareVolumes(uids: [String]) -> [String: Double] {
        var previous: [String: Double] = [:]
        for uid in uids {
            guard let deviceID = MultiOutputAudioService.deviceID(forUID: uid),
                  let volume = MultiOutputAudioService.outputVolume(deviceID),
                  MultiOutputAudioService.setOutputVolume(deviceID, 1)
            else { continue }
            previous[uid] = volume
        }
        return previous
    }

    nonisolated static func restoreHardwareVolumes(_ volumes: [String: Double]) {
        for (uid, volume) in volumes {
            guard let deviceID = MultiOutputAudioService.deviceID(forUID: uid) else { continue }
            _ = MultiOutputAudioService.setOutputVolume(deviceID, Float32(volume))
        }
    }
}
