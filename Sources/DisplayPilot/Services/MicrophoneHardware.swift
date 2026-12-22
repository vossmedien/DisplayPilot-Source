import Foundation

/// Access to input devices by UID. `inputVolumes` lists the settable volume
/// controls that together cover every input channel; empty when some channel
/// cannot be turned down.
@MainActor
protocol MicrophoneHardware: AnyObject {
    func defaultInputUID() -> String?
    func isConnected(uid: String) -> Bool
    func deviceName(uid: String) -> String?
    func muteState(uid: String) -> Bool?
    func canSetMute(uid: String) -> Bool
    func setMute(_ isMuted: Bool, uid: String) -> Bool
    func inputVolumes(uid: String) -> [UInt32: Float]
    func setInputVolume(_ volume: Float, element: UInt32, uid: String) -> Bool
    /// Calls `onChange` when the default input, the device list or the mute or
    /// volume of `uid` changes. Replaces an earlier observation.
    func observe(uid: String?, onChange: @escaping @MainActor () -> Void)
    func stopObserving()
}

/// What DisplayPilot itself changed on one device, persisted before the change.
struct MicrophoneMuteRecord: Codable, Equatable, Sendable {
    let uid: String
    /// nil: muted through the mute switch. Otherwise the volumes before.
    var previousVolumes: [UInt32: Float]?
}
