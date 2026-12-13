import CoreGraphics
import Foundation

struct MediaKeyRoutingSnapshot: Equatable, Sendable {
    struct Display: Equatable, Sendable {
        let id: UInt32
        let bounds: CGRect
        let isBuiltIn: Bool
        let isActive: Bool
        let interceptsBrightness: Bool
        let interceptsVolume: Bool
        let interceptsMute: Bool
        /// Prefix of this display's HDMI/DisplayPort audio device UID.
        var audioOutputUIDPrefix: String? = nil

        /// Volume keys belong to the active audio output. A display only takes
        /// them while macOS actually plays through that display.
        func intercepts(_ press: MediaKeyPress, activeAudioOutputUID: String?) -> Bool {
            if case .volume = press {
                guard let audioOutputUIDPrefix, let activeAudioOutputUID,
                      activeAudioOutputUID.uppercased().hasPrefix(audioOutputUIDPrefix)
                else { return false }
            }
            return intercepts(press)
        }

        func intercepts(_ press: MediaKeyPress) -> Bool {
            guard isActive, !isBuiltIn else { return false }
            switch press {
            case .brightness: return interceptsBrightness
            case .volume(.mute): return interceptsMute
            case .volume: return interceptsVolume
            }
        }
    }

    let generation: UInt64
    let displays: [Display]

    func display(at position: CGPoint?) -> Display? {
        guard let position else { return nil }
        let matches = displays.filter { $0.bounds.contains(position) }
        // Preserve the cursor resolver's preference for a mirrored built-in
        // display, so macOS keeps ownership of its native media keys.
        let preferredID = CursorDisplayResolver.preferredDisplayID(
            from: matches.map(\.id),
            builtInDisplayIDs: Set(matches.filter(\.isBuiltIn).map(\.id)),
            activeDisplayIDs: Set(matches.filter(\.isActive).map(\.id))
        )
        return matches.first(where: { $0.id == preferredID })
    }

    func permits(_ press: MediaKeyPress, for displayID: UInt32) -> Bool {
        displays.first(where: { $0.id == displayID })?.intercepts(press) == true
    }
}

final class MediaKeyRoutingState: @unchecked Sendable {
    private let lock = NSLock()
    private var value: MediaKeyRoutingSnapshot?

    func snapshot() -> MediaKeyRoutingSnapshot? {
        lock.withLock { value }
    }

    func replace(with snapshot: MediaKeyRoutingSnapshot?) {
        lock.withLock { value = snapshot }
    }
}
