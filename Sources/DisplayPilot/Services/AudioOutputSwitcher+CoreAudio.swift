import CoreAudio
import Foundation

@MainActor
final class CoreAudioOutputSwitchingHardware: AudioOutputSwitchingHardware {
    func outputCandidates() -> [AudioOutputCandidate] {
        MultiOutputAudioService.allDeviceIDs().compactMap { deviceID in
            guard let uid = MultiOutputAudioService.string(deviceID, kAudioDevicePropertyDeviceUID),
                  let name = MultiOutputAudioService.string(deviceID, kAudioObjectPropertyName)
            else { return nil }
            let canBeDefault = MultiOutputAudioService.uint32(
                deviceID, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioObjectPropertyScopeOutput
            )
            let transport = MultiOutputAudioService.uint32(deviceID, kAudioDevicePropertyTransportType)
            return AudioOutputCandidate(
                uid: uid,
                name: name,
                hasOutputStreams: MultiOutputAudioService.hasOutputStreams(deviceID),
                canBeDefault: canBeDefault == 1,
                isHidden: MultiOutputAudioService.uint32(deviceID, kAudioDevicePropertyIsHidden) == 1,
                isVirtual: transport == kAudioDeviceTransportTypeVirtual || transport == kAudioDeviceTransportTypeAggregate,
                isAlive: MultiOutputAudioService.uint32(deviceID, kAudioDevicePropertyDeviceIsAlive) != 0
            )
        }
    }

    func defaultOutputUID() -> String? {
        MultiOutputAudioService.defaultOutputUID()
    }

    func setDefaultOutput(uid: String) -> Bool {
        (try? MultiOutputAudioService.setDefaultOutput(uid: uid)) != nil
    }
}
