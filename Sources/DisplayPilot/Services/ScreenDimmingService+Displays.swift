import AppKit
import CoreGraphics

extension ScreenDimmingService {
    func currentDisplays() -> [DimmableDisplay] {
        let screensByID = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
            screen.displayPilotDirectDisplayID.map { ($0, screen) }
        })

        return onlineDisplayIDs()
            .map { makeDimmableDisplay(displayID: $0, screen: screensByID[$0]) }
            .sorted { lhs, rhs in
                if lhs.isBuiltIn != rhs.isBuiltIn {
                    return lhs.isBuiltIn
                }

                if lhs.frame.minX != rhs.frame.minX {
                    return lhs.frame.minX < rhs.frame.minX
                }

                return lhs.frame.minY < rhs.frame.minY
            }
    }

    private func makeDimmableDisplay(displayID: UInt32, screen: NSScreen?) -> DimmableDisplay {
        let persistentID = persistentID(for: displayID)
        return DimmableDisplay(
            id: displayID,
            persistentID: persistentID,
            name: displayName(displayID: displayID, screen: screen, persistentID: persistentID),
            frame: screen?.frame ?? CGDisplayBounds(displayID),
            isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
            vendorID: CGDisplayVendorNumber(displayID),
            productID: CGDisplayModelNumber(displayID)
        )
    }

    private func onlineDisplayIDs() -> [UInt32] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            return NSScreen.screens.compactMap(\.displayPilotDirectDisplayID)
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else {
            return NSScreen.screens.compactMap(\.displayPilotDirectDisplayID)
        }

        return Array(displays.prefix(Int(count)))
    }

    private func displayName(displayID: UInt32, screen: NSScreen?, persistentID: String?) -> String {
        if let screen, !Self.isGenericDisplayName(screen.localizedName) {
            return screen.localizedName
        }

        if let persistentID,
           let identity = DisplayIdentity.identity(forPersistentID: persistentID) {
            return identity.name
        }

        if let identity = DisplayIdentity.identity(
            forVendorID: CGDisplayVendorNumber(displayID),
            productID: CGDisplayModelNumber(displayID)
        ) {
            return identity.name
        }

        if CGDisplayIsBuiltin(displayID) != 0 {
            return DisplayIdentity.builtIn.name
        }

        if let screen {
            return screen.localizedName
        }

        return L10n.format("display.name.fallback", "Display %@", String(displayID))
    }

    private static func isGenericDisplayName(_ name: String) -> Bool {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty || normalized.hasPrefix("display ")
    }

    private func persistentID(for displayID: UInt32) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid)
        else {
            return nil
        }

        return string as String
    }
}
