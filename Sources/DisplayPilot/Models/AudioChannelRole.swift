import Foundation

/// Which part of the stereo mix one output plays. Assigning roles to devices
/// placed around a room turns several speakers into a wide stereo image.
enum AudioChannelRole: String, Codable, CaseIterable, Identifiable, Sendable {
    case stereo
    case left
    case right
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stereo: L10n.string("audio.channelRole.stereo", "Stereo")
        case .left: L10n.string("audio.channelRole.left", "Nur links")
        case .right: L10n.string("audio.channelRole.right", "Nur rechts")
        case .mono: L10n.string("audio.channelRole.mono", "Mono")
        }
    }

    /// Maps one captured stereo frame to the frame this device plays.
    @inline(__always)
    static func map(_ left: Float, _ right: Float, rawRole: Int) -> (Float, Float) {
        switch rawRole {
        case 1: return (left, left)
        case 2: return (right, right)
        case 3:
            let mid = (left + right) * 0.5
            return (mid, mid)
        default: return (left, right)
        }
    }

    /// Stable integer for the lock-free render path.
    var rawIndex: Int {
        switch self {
        case .stereo: 0
        case .left: 1
        case .right: 2
        case .mono: 3
        }
    }
}
