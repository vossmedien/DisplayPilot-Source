import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

enum AXWindowIdentifierResolver {
    private typealias AXWindowIDFunction = @convention(c) (
        AXUIElement,
        UnsafeMutablePointer<CGWindowID>
    ) -> AXError

    private static let copyWindowID: AXWindowIDFunction? = {
        guard let handle = dlopen(nil, RTLD_NOW),
              let symbol = dlsym(handle, "_AXUIElementGetWindow")
        else { return nil }
        return unsafeBitCast(symbol, to: AXWindowIDFunction.self)
    }()

    nonisolated static func resolvedWindowID(
        axWindowNumber: Int?,
        axWindow: AXUIElement?,
        processIdentifier: pid_t,
        visibleOwnerPIDByWindowID: [CGWindowID: pid_t]
    ) -> CGWindowID? {
        guard processIdentifier > 0,
              let windowID = candidateWindowID(
                  axWindowNumber: axWindowNumber,
                  axWindow: axWindow
              )
        else { return nil }
        if let visibleOwnerPID = visibleOwnerPIDByWindowID[windowID],
           visibleOwnerPID != processIdentifier {
            return nil
        }
        return windowID
    }

    nonisolated private static func candidateWindowID(
        axWindowNumber: Int?,
        axWindow: AXUIElement?
    ) -> CGWindowID? {
        if let axWindow,
           let elementWindowID = elementWindowID(for: axWindow) {
            return elementWindowID
        }
        if let axWindowNumber,
           axWindowNumber > 0,
           UInt64(axWindowNumber) <= UInt64(UInt32.max) {
            return CGWindowID(axWindowNumber)
        }
        return nil
    }

    nonisolated static func elementWindowID(for axWindow: AXUIElement) -> CGWindowID? {
        guard let copyWindowID else { return nil }
        var windowID = CGWindowID.zero
        guard copyWindowID(axWindow, &windowID) == .success,
              windowID > 0
        else { return nil }
        return windowID
    }
}
