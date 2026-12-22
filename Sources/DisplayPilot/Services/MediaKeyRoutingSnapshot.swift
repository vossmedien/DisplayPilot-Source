import CoreGraphics
import Foundation

struct MediaKeyRoutingSnapshot: Equatable, Sendable {
    struct LiveDisplayMatch: Equatable, Sendable {
        let id: UInt32
        let isBuiltIn: Bool
        let isActive: Bool
    }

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

    func display(
        at position: CGPoint?,
        liveDisplays: [LiveDisplayMatch]? = nil
    ) -> Display? {
        if let liveDisplays {
            guard let preferredID = CursorDisplayResolver.preferredDisplayID(
                from: liveDisplays.map(\.id),
                builtInDisplayIDs: Set(liveDisplays.filter(\.isBuiltIn).map(\.id)),
                activeDisplayIDs: Set(liveDisplays.filter(\.isActive).map(\.id))
            ), let live = liveDisplays.first(where: { $0.id == preferredID }) else {
                return nil
            }
            if let existing = displays.first(where: { $0.id == preferredID }) {
                if live.isBuiltIn && !existing.isBuiltIn || !live.isActive && existing.isActive {
                    return Display(
                        id: existing.id,
                        bounds: existing.bounds,
                        isBuiltIn: live.isBuiltIn,
                        isActive: live.isActive,
                        interceptsBrightness: existing.interceptsBrightness && !live.isBuiltIn,
                        interceptsVolume: existing.interceptsVolume && !live.isBuiltIn,
                        interceptsMute: existing.interceptsMute && !live.isBuiltIn,
                        audioOutputUIDPrefix: existing.audioOutputUIDPrefix
                    )
                }
                return existing
            }
            // Live CoreGraphics puts the cursor on a display absent from a stale
            // snapshot (e.g. during display reconfiguration). Never fall back to
            // stale cached bounds and misroute to another monitor.
            return Display(
                id: live.id,
                bounds: .zero,
                isBuiltIn: live.isBuiltIn,
                isActive: live.isActive,
                interceptsBrightness: false,
                interceptsVolume: false,
                interceptsMute: false
            )
        }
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
