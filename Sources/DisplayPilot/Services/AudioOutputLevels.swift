import CoreAudio
import Foundation

/// Hardware volume and mute of output devices, the part of CoreAudio that
/// playing together changes and has to put back.
protocol AudioOutputLevelControlling: Sendable {
    func isPresent(uid: String) -> Bool
    func volume(uid: String) -> Double?
    func setVolume(_ volume: Double, uid: String) -> Bool
    /// Returns the UIDs whose mute state changed.
    @discardableResult
    func setMuted(_ isMuted: Bool, uids: [String]) -> [String]
}

struct CoreAudioOutputLevels: AudioOutputLevelControlling {
    func isPresent(uid: String) -> Bool { MultiOutputAudioService.deviceID(forUID: uid) != nil }

    func volume(uid: String) -> Double? {
        MultiOutputAudioService.deviceID(forUID: uid).flatMap(MultiOutputAudioService.outputVolume)
    }

    func setVolume(_ volume: Double, uid: String) -> Bool {
        guard let deviceID = MultiOutputAudioService.deviceID(forUID: uid) else { return false }
        return MultiOutputAudioService.setOutputVolume(deviceID, Float32(volume))
    }

    func setMuted(_ isMuted: Bool, uids: [String]) -> [String] {
        MultiOutputAudioService.setMuted(isMuted, uids: uids)
    }
}

/// The part of the audio router that playing together drives.
@MainActor
protocol MultiOutputRouting: AnyObject {
    func startMultiOutput(_ plan: AudioRouter.MultiOutputPlan, forceRestart: Bool) async throws -> [String]
    func stopMultiOutput() async
    func updateOutput(_ output: SynchronizedAudioOutputEngine.Output)
    func setMultiOutputMasterGain(_ gain: Float)
}

extension AudioRouter: MultiOutputRouting {}
