import AppKit
import CoreGraphics
import Foundation

extension NativeDisplayClient {
    func displayConnections(
        onlineDisplays: [CGDirectDisplayID],
        activeDisplays: [CGDirectDisplayID]
    ) -> [DisplayConnection] {
        let activeDisplaySet = Set(activeDisplays)

        return onlineDisplays.map { displayID in
            DisplayConnection(
                displayID: displayID,
                persistentID: persistentID(for: displayID),
                frame: CGDisplayBounds(displayID),
                isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
                isActive: activeDisplaySet.contains(displayID),
                isMirrored: CGDisplayIsInMirrorSet(displayID) != 0 ||
                    CGDisplayMirrorsDisplay(displayID) != kCGNullDirectDisplay,
                hardwareIdentity: hardwareIdentity(for: displayID)
            )
        }
    }

    func state(from connections: [DisplayConnection]) -> DisplayLayoutState {
        let targets = externalDisplayTargets()
        let onlineExternalConnections = connections.filter { !$0.isBuiltIn }
        let activeExternalConnections = onlineExternalConnections.filter(\.isWorkspaceActive)
        let onlineExternalKeys = Set(onlineExternalConnections.map(\.key))
        let activeExternalKeys = Set(activeExternalConnections.map(\.key))
        let activeExternalDisplays = Set(
            ManagedExternalDisplay.allCases.filter { externalDisplay in
                targets[externalDisplay].map { activeExternalKeys.contains(DisplayConnection.key(displayID: $0.id, persistentID: persistentID(for: $0.id))) } ?? false
            }
        )

        if onlineExternalConnections.isEmpty {
            return .builtInMirrored
        }

        if activeExternalKeys.isEmpty {
            return .builtInMirrored
        }

        if onlineExternalConnections.count == 1, activeExternalDisplays == [.lg] {
            return .builtInAndLG
        }

        if onlineExternalConnections.count == 1, activeExternalDisplays == [.ultrawide] {
            return .builtInAndUltrawide
        }

        if activeExternalKeys == onlineExternalKeys {
            return .extended
        }

        return .partial(
            activeDisplayCount: activeExternalConnections.count,
            totalExternalDisplayCount: onlineExternalConnections.count
        )
    }

    func builtInDisplayID(in displays: [CGDirectDisplayID]) -> CGDirectDisplayID {
        displays.first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    func persistentID(for displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid)
        else {
            return nil
        }

        return string as String
    }

    func hardwareIdentity(for displayID: CGDirectDisplayID) -> DisplayHardwareIdentity? {
        let vendorID = CGDisplayVendorNumber(displayID)
        let productID = CGDisplayModelNumber(displayID)
        guard vendorID != 0 || productID != 0 else {
            return nil
        }

        let serialNumber = CGDisplaySerialNumber(displayID)
        return DisplayHardwareIdentity(
            vendorID: vendorID,
            productID: productID,
            serialNumber: serialNumber == 0 ? nil : serialNumber,
            isBuiltIn: CGDisplayIsBuiltin(displayID) != 0
        )
    }

    func onlineDisplayIDs() throws -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        let countError = CGGetOnlineDisplayList(0, nil, &count)
        guard countError == .success else {
            throw NativeDisplayError.configurationFailed(countError)
        }

        guard count > 0 else {
            throw NativeDisplayError.noOnlineDisplays
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let listError = CGGetOnlineDisplayList(count, &displays, &count)
        guard listError == .success else {
            throw NativeDisplayError.configurationFailed(listError)
        }

        return Array(displays.prefix(Int(count)))
    }

    func activeDisplayIDs() throws -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        let countError = CGGetActiveDisplayList(0, nil, &count)
        guard countError == .success else {
            throw NativeDisplayError.configurationFailed(countError)
        }

        guard count > 0 else {
            throw NativeDisplayError.noOnlineDisplays
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let listError = CGGetActiveDisplayList(count, &displays, &count)
        guard listError == .success else {
            throw NativeDisplayError.configurationFailed(listError)
        }

        return Array(displays.prefix(Int(count)))
    }
}
