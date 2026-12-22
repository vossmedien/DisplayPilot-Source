import CoreAudio
import Foundation

struct AudioOutputDevice: Identifiable, Equatable, Hashable, Sendable {
    let uid: String
    let name: String
    let isBuiltIn: Bool
    /// Reported output path latency (device, safety offset, buffer, stream).
    let reportedLatencyMilliseconds: Double
    /// Changes when a device reconnects under the same UID.
    var objectID: AudioObjectID = 0

    var id: String { uid }
}

enum MultiOutputAudioError: LocalizedError, Equatable {
    case tooFewDevices
    case deviceMissing
    case coreAudio(OSStatus)

    var errorDescription: String? {
        switch self {
        case .tooFewDevices:
            L10n.string("audio.multiOutput.error.tooFew", "Wähle mindestens zwei angeschlossene Ausgabegeräte.")
        case .deviceMissing:
            L10n.string("audio.multiOutput.error.missing", "Ein ausgewähltes Ausgabegerät ist nicht mehr angeschlossen.")
        case .coreAudio(let status):
            L10n.format("audio.multiOutput.error.coreAudio", "macOS hat die Audioänderung abgelehnt (%d).", Int(status))
        }
    }
}

/// CoreAudio access for synchronized multi-output. It never modifies
/// aggregate devices created elsewhere (e.g. in Audio MIDI Setup).
enum MultiOutputAudioService {
    static let legacyDeviceUID = "de.vossmedien.DisplayPilot.multi-output"

    static func connectedOutputDevices() -> [AudioOutputDevice] {
        allDeviceIDs().compactMap { deviceID in
            let transport = uint32(deviceID, kAudioDevicePropertyTransportType) ?? 0
            guard hasOutputStreams(deviceID),
                  uint32(deviceID, kAudioDevicePropertyDeviceIsAlive) ?? 0 != 0,
                  transport != kAudioDeviceTransportTypeAggregate,
                  transport != kAudioDeviceTransportTypeVirtual,
                  let uid = string(deviceID, kAudioDevicePropertyDeviceUID), uid != legacyDeviceUID,
                  let name = string(deviceID, kAudioObjectPropertyName)
            else { return nil }
            return AudioOutputDevice(
                uid: uid,
                name: name,
                isBuiltIn: transport == kAudioDeviceTransportTypeBuiltIn,
                reportedLatencyMilliseconds: reportedLatencyMilliseconds(deviceID),
                objectID: deviceID
            )
        }
    }

    static func defaultOutputUID() -> String? {
        let deviceID: AudioObjectID? = systemValue(kAudioHardwarePropertyDefaultOutputDevice)
        return deviceID.flatMap { string($0, kAudioDevicePropertyDeviceUID) }
    }

    static func setDefaultOutput(uid: String) throws {
        guard var deviceID = deviceID(forUID: uid) else { throw MultiOutputAudioError.deviceMissing }
        var address = globalAddress(kAudioHardwarePropertyDefaultOutputDevice)
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioObjectID>.size), &deviceID
        )
        guard status == noErr else { throw MultiOutputAudioError.coreAudio(status) }
    }

    /// Removes the aggregate device of the former implementation and, if it
    /// was the default output, restores the output that was active before it.
    static func removeLegacyDevice(restoringDefault previousUID: String?) {
        guard let legacyID = deviceID(forUID: legacyDeviceUID) else { return }
        if defaultOutputUID() == legacyDeviceUID {
            let fallback = connectedOutputDevices().first(where: \.isBuiltIn)?.uid
            if let target = previousUID.flatMap({ deviceID(forUID: $0) != nil ? $0 : nil }) ?? fallback {
                try? setDefaultOutput(uid: target)
            }
        }
        AudioHardwareDestroyAggregateDevice(legacyID)
    }

    /// Sets mute on each device that supports it; returns the UIDs whose state changed.
    @discardableResult
    static func setMuted(_ isMuted: Bool, uids: [String]) -> [String] {
        uids.filter { uid in
            guard let deviceID = deviceID(forUID: uid),
                  let current = uint32(deviceID, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput),
                  (current != 0) != isMuted
            else { return false }
            var value: UInt32 = isMuted ? 1 : 0
            var address = outputAddress(kAudioDevicePropertyMute)
            return AudioObjectSetPropertyData(deviceID, &address, 0, nil, 4, &value) == noErr
        }
    }
}
