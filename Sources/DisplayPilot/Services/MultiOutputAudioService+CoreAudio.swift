import CoreAudio
import Foundation

/// Thin CoreAudio property accessors used by `MultiOutputAudioService`.
extension MultiOutputAudioService {
    static func nominalSampleRate(_ deviceID: AudioObjectID) -> Double? {
        float64(deviceID, kAudioDevicePropertyNominalSampleRate).flatMap { $0 > 0 ? $0 : nil }
    }

    static func deviceID(forUID uid: String) -> AudioObjectID? {
        var address = globalAddress(kAudioHardwarePropertyTranslateUIDToDevice)
        var cfUID = uid as CFString
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &cfUID) { uidPointer in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<CFString>.size), uidPointer, &size, &deviceID
            )
        }
        return status == noErr && deviceID != kAudioObjectUnknown ? deviceID : nil
    }

    static func reportedLatencyMilliseconds(_ deviceID: AudioObjectID) -> Double {
        let sampleRate = float64(deviceID, kAudioDevicePropertyNominalSampleRate) ?? 48_000
        let frames = [kAudioDevicePropertyLatency, kAudioDevicePropertySafetyOffset, kAudioDevicePropertyBufferFrameSize]
            .compactMap { uint32(deviceID, $0, scope: kAudioObjectPropertyScopeOutput) }
            .reduce(0, +)
        let streamFrames = outputStreams(deviceID).first.flatMap { uint32($0, kAudioStreamPropertyLatency) } ?? 0
        return Double(frames + streamFrames) / sampleRate * 1_000
    }

    static func allDeviceIDs() -> [AudioObjectID] {
        var address = globalAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func hasOutputStreams(_ deviceID: AudioObjectID) -> Bool {
        !outputStreams(deviceID).isEmpty
    }

    static func outputStreams(_ deviceID: AudioObjectID) -> [AudioObjectID] {
        var address = outputAddress(kAudioDevicePropertyStreams)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func outputVolume(_ deviceID: AudioObjectID) -> Double? {
        for element in [kAudioObjectPropertyElementMain, 1] {
            var address = outputAddress(kAudioDevicePropertyVolumeScalar, element: element)
            var value: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectHasProperty(deviceID, &address),
               AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr {
                return Double(value)
            }
        }
        return nil
    }

    static func setOutputVolume(_ deviceID: AudioObjectID, _ value: Float32) -> Bool {
        var didSet = false
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = outputAddress(kAudioDevicePropertyVolumeScalar, element: element)
            var settable: DarwinBoolean = false
            guard AudioObjectHasProperty(deviceID, &address),
                  AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr, settable.boolValue
            else { continue }
            var volume = value
            if AudioObjectSetPropertyData(deviceID, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume) == noErr {
                didSet = true
                if element == kAudioObjectPropertyElementMain { break }
            }
        }
        return didSet
    }

    static func globalAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func outputAddress(
        _ selector: AudioObjectPropertySelector,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: element)
    }

    static func systemValue(_ selector: AudioObjectPropertySelector) -> AudioObjectID? {
        var address = globalAddress(selector)
        var value = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &value)
        return status == noErr && value != kAudioObjectUnknown ? value : nil
    }

    static func uint32(
        _ objectID: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func float64(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Float64? {
        var address = globalAddress(selector)
        var value: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        return AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func string(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = globalAddress(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr, let value else {
            return nil
        }
        return value.takeRetainedValue() as String
    }
}
