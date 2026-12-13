import CoreGraphics
import Foundation

/// HDMI/DisplayPort audio can stay stuck after a display was switched off or
/// reconnected: macOS lists the device but refuses to start it
/// (`kAudioHardwareNotRunningError`). Renegotiating the video link – a short
/// switch to a lower refresh rate and back to the exact current mode – brings
/// the audio channel back. The screen flickers briefly.
enum DisplayAudioLinkRecovery {
    /// Online external displays whose audio device has one of these UIDs.
    static func displayIDs(forAudioUIDs uids: [String]) -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return [] }
        return displays.prefix(Int(count)).filter { displayID in
            guard CGDisplayIsBuiltin(displayID) == 0 else { return false }
            let prefix = DisplayAudioOutputIdentity.uidPrefix(
                vendorID: CGDisplayVendorNumber(displayID), productID: CGDisplayModelNumber(displayID)
            )
            return uids.contains { $0.uppercased().hasPrefix(prefix) }
        }
    }

    /// Blocks for a few seconds; call off the main actor.
    static func renegotiate(_ displayIDs: [CGDirectDisplayID]) {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        for displayID in displayIDs {
            guard let current = CGDisplayCopyDisplayMode(displayID),
                  let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode],
                  let temporary = modes
                    .filter({ $0.width == current.width && $0.pixelWidth == current.pixelWidth
                        && $0.refreshRate < current.refreshRate - 1 })
                    .max(by: { $0.refreshRate < $1.refreshRate })
            else { continue }
            apply(temporary, to: displayID)
            Thread.sleep(forTimeInterval: 2)
            let refreshed = (CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode]) ?? modes
            if let original = refreshed.first(where: { $0.ioDisplayModeID == current.ioDisplayModeID }) {
                apply(original, to: displayID)
            }
            Thread.sleep(forTimeInterval: 2)
        }
    }

    private static func apply(_ mode: CGDisplayMode, to displayID: CGDirectDisplayID) {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        CGConfigureDisplayWithDisplayMode(config, displayID, mode, nil)
        CGCompleteDisplayConfiguration(config, .permanently)
    }
}
