import CoreGraphics
import Foundation

struct RememberedDisplayPlacement: Codable, Equatable, Sendable {
    var displayKey: String
    var lastKnownDisplayID: UInt32?
    var origin: RememberedDisplayPoint
    var isBuiltIn: Bool
    var width: Int?
    var height: Int?
    var refreshRate: Double?
    var hardwareIdentity: DisplayHardwareIdentity?

    init(connection: DisplayConnection) {
        self.displayKey = connection.key
        self.lastKnownDisplayID = connection.displayID
        self.origin = RememberedDisplayPoint(connection.frame.origin)
        self.isBuiltIn = connection.isBuiltIn
        self.hardwareIdentity = connection.hardwareIdentity
        if let mode = CGDisplayCopyDisplayMode(connection.displayID) {
            self.width = mode.width
            self.height = mode.height
            self.refreshRate = mode.refreshRate > 0 ? mode.refreshRate : nil
        } else {
            self.width = Int(connection.frame.width.rounded())
            self.height = Int(connection.frame.height.rounded())
            self.refreshRate = nil
        }
    }

    private init(
        displayKey: String,
        lastKnownDisplayID: UInt32?,
        origin: RememberedDisplayPoint,
        isBuiltIn: Bool,
        width: Int?,
        height: Int?,
        refreshRate: Double?,
        hardwareIdentity: DisplayHardwareIdentity?
    ) {
        self.displayKey = displayKey
        self.lastKnownDisplayID = lastKnownDisplayID
        self.origin = origin
        self.isBuiltIn = isBuiltIn
        self.width = width
        self.height = height
        self.refreshRate = refreshRate
        self.hardwareIdentity = hardwareIdentity
    }

    func remapped(to connection: DisplayConnection) -> RememberedDisplayPlacement {
        RememberedDisplayPlacement(
            displayKey: connection.key,
            lastKnownDisplayID: connection.displayID,
            origin: origin,
            isBuiltIn: connection.isBuiltIn,
            width: width,
            height: height,
            refreshRate: refreshRate,
            hardwareIdentity: connection.hardwareIdentity
        )
    }

    func legacyMatchScore(for connection: DisplayConnection) -> Int? {
        let connectionWidth = Int(connection.frame.width.rounded())
        let connectionHeight = Int(connection.frame.height.rounded())
        var score = isBuiltIn ? 2_000 : 0

        if width == connectionWidth, height == connectionHeight {
            return score + 1_500
        }

        guard let width,
              let height,
              height > 0,
              connectionHeight > 0
        else {
            return nil
        }

        let storedAspectRatio = Double(width) / Double(height)
        let currentAspectRatio = Double(connectionWidth) / Double(connectionHeight)
        let aspectRatioDifference = abs(storedAspectRatio - currentAspectRatio)
        guard aspectRatioDifference < 0.08 else {
            return nil
        }

        score += max(0, 500 - Int(aspectRatioDifference * 1_000))
        return score
    }
}
