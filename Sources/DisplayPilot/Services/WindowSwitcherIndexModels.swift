import ApplicationServices
import CoreGraphics
import Foundation

enum WindowSwitcherAXWindowNumberValidator {
    nonisolated static func resolvedWindowID(
        axWindowNumber: Int?,
        axWindow: AXUIElement? = nil,
        processIdentifier: pid_t,
        visibleOwnerPIDByWindowID: [CGWindowID: pid_t]
    ) -> CGWindowID? {
        AXWindowIdentifierResolver.resolvedWindowID(
            axWindowNumber: axWindowNumber,
            axWindow: axWindow,
            processIdentifier: processIdentifier,
            visibleOwnerPIDByWindowID: visibleOwnerPIDByWindowID
        )
    }
}

struct CGWindowInfo {
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let title: String
    let frame: CGRect

    static func snapshot() -> [CGWindowInfo] {
        guard
            let rawWindows = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
            ) as? [[String: Any]]
        else {
            return []
        }

        return rawWindows.compactMap { dictionary in
            guard
                let windowNumber = dictionary[kCGWindowNumber as String] as? UInt32,
                let ownerPID = dictionary[kCGWindowOwnerPID as String] as? pid_t,
                let boundsDictionary = dictionary[kCGWindowBounds as String] as? [String: Any],
                let frame = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)
            else {
                return nil
            }

            return CGWindowInfo(
                windowID: windowNumber,
                processIdentifier: ownerPID,
                title: dictionary[kCGWindowName as String] as? String ?? "",
                frame: frame
            )
        }
    }
}

struct WindowSwitcherWindowFingerprint: Equatable {
    let processIdentifier: pid_t
    let title: String
    let frame: CGRect?

    var stableKey: String {
        let frameText = frame.map {
            "\($0.origin.x.rounded())-\($0.origin.y.rounded())-\($0.size.width.rounded())-\($0.size.height.rounded())"
        } ?? "noframe"
        return WindowRecoveryService.stableTitleHash("\(processIdentifier)-\(title)-\(frameText)")
    }
}
