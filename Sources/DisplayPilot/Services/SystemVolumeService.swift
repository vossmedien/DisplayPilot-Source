import CoreAudio
import Foundation

protocol SystemVolumeControlling {
    func outputVolume() -> Double?
    func setOutputVolume(_ normalizedVolume: Double)
}

/// Display audio devices carry the EDID vendor and byte-swapped product ID in
/// their CoreAudio UID, e.g. LG 0x1E6D/0x83CD → "1E6DCD83-…".
enum DisplayAudioOutputIdentity {
    static func uidPrefix(vendorID: UInt32, productID: UInt32) -> String {
        String(format: "%04X%02X%02X", vendorID & 0xFFFF, productID & 0xFF, (productID >> 8) & 0xFF)
    }
}

struct SystemVolumeService: SystemVolumeControlling {
    func defaultOutputDeviceUID() -> String? {
        guard let deviceID = defaultOutputDeviceID() else { return nil }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &uid) == noErr,
              let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    func outputVolume() -> Double? {
        guard let deviceID = defaultOutputDeviceID() else {
            return nil
        }

        if let mainValue = scalarVolume(for: deviceID, channel: kAudioObjectPropertyElementMain) {
            return mainValue
        }

        let channelValues = [1, 2].compactMap { channel in
            scalarVolume(for: deviceID, channel: AudioObjectPropertyElement(channel))
        }

        guard !channelValues.isEmpty else {
            return nil
        }

        return channelValues.reduce(0, +) / Double(channelValues.count)
    }

    func setOutputVolume(_ normalizedVolume: Double) {
        guard let deviceID = defaultOutputDeviceID() else {
            return
        }

        let clampedVolume = Float32(min(max(normalizedVolume, 0), 1))
        if setScalarVolume(clampedVolume, for: deviceID, channel: kAudioObjectPropertyElementMain) {
            return
        }

        _ = setScalarVolume(clampedVolume, for: deviceID, channel: 1)
        _ = setScalarVolume(clampedVolume, for: deviceID, channel: 2)
    }

    private func defaultOutputDeviceID() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )

        guard status == noErr, deviceID != kAudioObjectUnknown else {
            return nil
        }

        return deviceID
    }

    private func scalarVolume(
        for deviceID: AudioObjectID,
        channel: AudioObjectPropertyElement
    ) -> Double? {
        var address = volumeAddress(channel: channel)
        guard AudioObjectHasProperty(deviceID, &address) else {
            return nil
        }

        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        guard status == noErr else {
            return nil
        }

        return Double(min(max(value, 0), 1))
    }

    private func setScalarVolume(
        _ value: Float32,
        for deviceID: AudioObjectID,
        channel: AudioObjectPropertyElement
    ) -> Bool {
        var address = volumeAddress(channel: channel)
        guard AudioObjectHasProperty(deviceID, &address) else {
            return false
        }

        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr,
              isSettable.boolValue
        else {
            return false
        }

        var mutableValue = value
        let size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &mutableValue)
        return status == noErr
    }

    private func volumeAddress(channel: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: channel
        )
    }
}
