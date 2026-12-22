import CoreAudio
import Foundation

@MainActor
final class CoreAudioMicrophoneHardware: MicrophoneHardware {
    private struct Listener {
        let objectID: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    private var listeners: [Listener] = []
    private var observedDeviceID: AudioObjectID?
    private var onChange: (@MainActor () -> Void)?

    func defaultInputUID() -> String? {
        MultiOutputAudioService.systemValue(kAudioHardwarePropertyDefaultInputDevice)
            .flatMap { MultiOutputAudioService.string($0, kAudioDevicePropertyDeviceUID) }
    }

    func isConnected(uid: String) -> Bool { deviceID(uid) != nil }

    func deviceName(uid: String) -> String? {
        deviceID(uid).flatMap { MultiOutputAudioService.string($0, kAudioObjectPropertyName) }
    }

    func muteState(uid: String) -> Bool? {
        deviceID(uid)
            .flatMap { MultiOutputAudioService.uint32($0, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeInput) }
            .map { $0 != 0 }
    }

    func canSetMute(uid: String) -> Bool {
        deviceID(uid).map { isSettable($0, Self.address(kAudioDevicePropertyMute)) } ?? false
    }

    func setMute(_ isMuted: Bool, uid: String) -> Bool {
        guard let deviceID = deviceID(uid) else { return false }
        var address = Self.address(kAudioDevicePropertyMute)
        var value: UInt32 = isMuted ? 1 : 0
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    func inputVolumes(uid: String) -> [UInt32: Float] {
        guard let deviceID = deviceID(uid) else { return [:] }
        if let main = volume(deviceID, element: kAudioObjectPropertyElementMain) {
            return [kAudioObjectPropertyElementMain: main]
        }
        let channels = inputChannelCount(deviceID)
        guard channels > 0 else { return [:] }
        var result: [UInt32: Float] = [:]
        for element in 1...channels {
            guard let value = volume(deviceID, element: element) else { return [:] }
            result[element] = value
        }
        return result
    }

    func setInputVolume(_ volume: Float, element: UInt32, uid: String) -> Bool {
        guard let deviceID = deviceID(uid) else { return false }
        var address = Self.address(kAudioDevicePropertyVolumeScalar, element: element)
        var value = Float32(volume)
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }

    func observe(uid: String?, onChange: @escaping @MainActor () -> Void) {
        let deviceID = uid.flatMap { self.deviceID($0) }
        self.onChange = onChange
        guard listeners.isEmpty || deviceID != observedDeviceID else { return }
        removeListeners()
        observedDeviceID = deviceID
        let system = AudioObjectID(kAudioObjectSystemObject)
        listen(system, MultiOutputAudioService.globalAddress(kAudioHardwarePropertyDefaultInputDevice))
        listen(system, MultiOutputAudioService.globalAddress(kAudioHardwarePropertyDevices))
        guard let deviceID else { return }
        listen(deviceID, Self.address(kAudioDevicePropertyMute))
        for element in 0...max(inputChannelCount(deviceID), 0) {
            listen(deviceID, Self.address(kAudioDevicePropertyVolumeScalar, element: element))
        }
    }

    func stopObserving() {
        removeListeners()
        observedDeviceID = nil
        onChange = nil
    }

    private func listen(_ objectID: AudioObjectID, _ address: AudioObjectPropertyAddress) {
        var address = address
        guard AudioObjectHasProperty(objectID, &address) else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.onChange?() }
        }
        if AudioObjectAddPropertyListenerBlock(objectID, &address, .main, block) == noErr {
            listeners.append(Listener(objectID: objectID, address: address, block: block))
        }
    }

    private func removeListeners() {
        for var listener in listeners {
            AudioObjectRemovePropertyListenerBlock(listener.objectID, &listener.address, .main, listener.block)
        }
        listeners.removeAll()
    }

    private func deviceID(_ uid: String) -> AudioObjectID? {
        MultiOutputAudioService.deviceID(forUID: uid)
    }

    private func volume(_ deviceID: AudioObjectID, element: UInt32) -> Float? {
        var address = Self.address(kAudioDevicePropertyVolumeScalar, element: element)
        guard isSettable(deviceID, address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func isSettable(_ deviceID: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(deviceID, &address)
            && AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr
            && settable.boolValue
    }

    private func inputChannelCount(_ deviceID: AudioObjectID) -> UInt32 {
        var address = Self.address(kAudioDevicePropertyStreamConfiguration)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let data = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { data.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, data) == noErr else { return 0 }
        let buffers = UnsafeMutableAudioBufferListPointer(data.assumingMemoryBound(to: AudioBufferList.self))
        return buffers.reduce(0) { $0 + $1.mNumberChannels }
    }

    private static func address(
        _ selector: AudioObjectPropertySelector,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeInput, mElement: element)
    }
}
