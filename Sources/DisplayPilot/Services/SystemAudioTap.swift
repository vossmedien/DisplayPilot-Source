import CoreAudio
import Foundation

/// Creates the global system-audio tap used for synchronized multi-output.
/// It exists only while the user plays through several devices.
enum SystemAudioTap {
    struct Tap {
        let id: AudioObjectID
        let uuid: UUID
        let description: CATapDescription
    }

    /// Everything except DisplayPilot itself and `excludedProcesses` (apps
    /// with their own level, captured by their own tap).
    static func createGlobal(excluding excludedProcesses: [AudioObjectID]) throws -> Tap {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: globalExclusions(excludedProcesses))
        description.name = "DisplayPilot Mehrfachausgabe"
        return try create(description)
    }

    /// Only the given processes of one app, mixed down to stereo.
    static func createApp(processes: [AudioObjectID]) throws -> Tap {
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "DisplayPilot App-Lautstärke"
        return try create(description)
    }

    /// Changes which processes a running tap covers without recreating it,
    /// so playing audio continues without a gap.
    static func update(_ tap: Tap, processes: [AudioObjectID], isGlobal: Bool) {
        tap.description.processes = isGlobal ? globalExclusions(processes) : processes
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyDescription, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        // The property holds a CFTypeRef: pass a pointer to the object reference.
        var reference = Unmanaged.passUnretained(tap.description).toOpaque()
        AudioObjectSetPropertyData(tap.id, &address, 0, nil, UInt32(MemoryLayout<UnsafeMutableRawPointer>.size), &reference)
    }

    private static func globalExclusions(_ processes: [AudioObjectID]) -> [AudioObjectID] {
        (ownProcessObjectID().map { [$0] } ?? []) + processes
    }

    private static func create(_ description: CATapDescription) throws -> Tap {
        description.isPrivate = true
        // Tapped apps fall silent on their original output; DisplayPilot plays them instead.
        description.muteBehavior = .mutedWhenTapped
        var tapID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw SynchronizedAudioOutputEngine.EngineError.coreAudio("tap", status) }
        return Tap(
            id: tapID,
            uuid: description.uuid,
            description: description
        )
    }

    /// The tap's current ASBD describes the frames delivered by its reader;
    /// the aggregate's nominal clock rate can differ from this data rate.
    static func sampleRate(of tapID: AudioObjectID) throws -> Double {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format)
        guard status == noErr, format.mSampleRate.isFinite, format.mSampleRate > 0 else {
            throw SynchronizedAudioOutputEngine.EngineError.coreAudio(
                "tap-format", status == noErr ? kAudioHardwareUnspecifiedError : status
            )
        }
        return format.mSampleRate
    }

    /// A private aggregate whose input stream carries the tap; the clock
    /// device drives its I/O cycle.
    static func makeReaderDevice(tapUUID: UUID, clockDeviceUID: String) throws -> AudioObjectID {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "DisplayPilot Tap Reader",
            kAudioAggregateDeviceUIDKey: "de.vossmedien.DisplayPilot.tap-reader.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceMainSubDeviceKey: clockDeviceUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: clockDeviceUID]],
            kAudioAggregateDeviceTapAutoStartKey: 1,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUUID.uuidString, kAudioSubTapDriftCompensationKey: 1]]
        ]
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &deviceID)
        guard status == noErr else { throw SynchronizedAudioOutputEngine.EngineError.coreAudio("reader", status) }
        return deviceID
    }

    private static func ownProcessObjectID() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        var pid = ProcessInfo.processInfo.processIdentifier
        var objectID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &objectID
        )
        return status == noErr && objectID != kAudioObjectUnknown ? objectID : nil
    }
}
