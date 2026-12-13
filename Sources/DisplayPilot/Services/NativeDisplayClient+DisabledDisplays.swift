import CoreGraphics
import Foundation
import IOKit

extension NativeDisplayClient {
    /// Display IDs are small, increasing integers on Apple silicon. Probing the
    /// first 512 costs roughly 20 ms and stays off the main actor.
    static let disabledDisplayProbeLimit: CGDirectDisplayID = 512

    /// External displays that were switched off with `CGSConfigureDisplayEnabled`.
    /// macOS removes them from the online list and System Settings, yet keeps
    /// their hardware identity readable while they stay connected.
    func disabledDisplays(onlineDisplays: [CGDirectDisplayID]) -> [DisabledDisplay] {
        let onlineSerializedIdentities = Set(
            onlineDisplays.compactMap(hardwareIdentity(for:)).filter { $0.serialNumber != nil }
        )
        var seenIdentities: Set<DisplayHardwareIdentity> = []
        return switchedOffDisplayCandidates(onlineDisplays: onlineDisplays).filter { display in
            !display.hardwareIdentity.isBuiltIn &&
                // A reconnected monitor can leave a stale ID behind; the online one wins.
                !onlineSerializedIdentities.contains(display.hardwareIdentity) &&
                seenIdentities.insert(display.hardwareIdentity).inserted
        }
    }

    /// Every offline display ID whose hardware identity is still readable,
    /// including the built-in panel and stale IDs of unplugged monitors. Only
    /// switching one on tells them apart (see `switchOnDisplay`).
    func switchedOffDisplayCandidates(onlineDisplays: [CGDirectDisplayID]) -> [DisabledDisplay] {
        let onlineDisplaySet = Set(onlineDisplays)
        return (CGDirectDisplayID(1)...Self.disabledDisplayProbeLimit).compactMap { displayID in
            guard !onlineDisplaySet.contains(displayID),
                  CGDisplayIsOnline(displayID) == 0,
                  CGDisplayVendorNumber(displayID) != 0xFFFF_FFFF,
                  let identity = hardwareIdentity(for: displayID)
            else { return nil }
            return DisabledDisplay(displayID: displayID, hardwareIdentity: identity)
        }
    }

    /// Switches a disabled display back on as part of the extended desktop.
    /// Once unmirrored, macOS restores the arrangement it had before the
    /// display was switched off, including which display is main.
    func reactivateDisabledDisplay(_ displayID: CGDirectDisplayID) throws -> DisplaySnapshot {
        guard CGDisplayIsBuiltin(displayID) == 0, hardwareIdentity(for: displayID) != nil else {
            throw NativeDisplayError.missingDisplay(displayID)
        }
        try switchOnDisplay(displayID)

        DisplayPilotLog.display.info("Disabled display reactivated")
        return try snapshot()
    }

    /// Switches a display on as an independent, unmirrored workspace. Throws
    /// `missingDisplay` when macOS refuses because no monitor is plugged in
    /// behind the ID any more.
    func switchOnDisplay(_ displayID: CGDirectDisplayID) throws {
        do {
            try commitDisplayPreparation { config in
                try configureDisplayEnabled(displayID, isEnabled: true, in: config)
            }
        } catch where DisplayEnabledStateWrite.isRejectedAsNotConnected(
            error,
            isOnline: CGDisplayIsOnline(displayID) != 0
        ) {
            throw NativeDisplayError.missingDisplay(displayID)
        }
        // The write was accepted: wait for the link instead of writing again,
        // which macOS would reject while the display is still coming up.
        try waitUntilDisplayIsOnline(displayID)
        try applyDisplayEnabledStateUntilConverges(displayID, isEnabled: true)
    }

    /// Switches on every switched-off display that is still plugged in, so
    /// "all displays" and a target that is currently off can be applied.
    /// Stale IDs of unplugged monitors are skipped; the built-in panel stays
    /// off while the lid is closed.
    @discardableResult
    func switchOnSwitchedOffDisplays(
        onlineDisplays: [CGDirectDisplayID],
        matching isWanted: (DisabledDisplay) -> Bool = { _ in true }
    ) throws -> Bool {
        let isLidClosed = Self.isBuiltInLidClosed()
        var switchedOnSerializedIdentities: Set<DisplayHardwareIdentity> = []
        var switchedOnCount = 0
        for display in switchedOffDisplayCandidates(onlineDisplays: onlineDisplays)
            where isWanted(display) && !(display.hardwareIdentity.isBuiltIn && isLidClosed) {
            // Monitors without a serial number can be identical twins; only a
            // serial proves that a further ID is a stale copy of one switched on.
            guard !switchedOnSerializedIdentities.contains(display.hardwareIdentity) else { continue }
            do {
                try switchOnDisplay(display.displayID)
                switchedOnCount += 1
                if display.hardwareIdentity.serialNumber != nil {
                    switchedOnSerializedIdentities.insert(display.hardwareIdentity)
                }
            } catch NativeDisplayError.missingDisplay {
                DisplayPilotLog.display.info("Skipped a switched-off display ID without a connected monitor")
            }
        }
        if switchedOnCount > 0 {
            DisplayPilotLog.display.info("Switched on \(switchedOnCount, privacy: .public) switched-off display(s)")
        }
        return switchedOnCount > 0
    }

    /// A closed lid keeps the built-in panel offline; switching it on there
    /// would put the only workspace behind the lid.
    static func isBuiltInLidClosed() -> Bool {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != 0 else { return false }
        defer { IOObjectRelease(rootDomain) }
        let state = IORegistryEntryCreateCFProperty(
            rootDomain,
            "AppleClamshellState" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue()
        return (state as? Bool) ?? false
    }

    private func waitUntilDisplayIsOnline(_ displayID: CGDirectDisplayID) throws {
        // HDMI TVs need a few seconds for the link handshake.
        for _ in 0..<80 {
            if try onlineDisplayIDs().contains(displayID) { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw NativeDisplayError.configurationDidNotConverge(expected: [displayID], actual: try activeDisplayIDs())
    }
}
