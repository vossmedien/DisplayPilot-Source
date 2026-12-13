import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

struct SkyLightWindowSpaceAPI {
    typealias MainConnectionFunction = @convention(c) () -> Int32
    typealias CopyManagedDisplaySpacesFunction =
        @convention(c) (Int32) -> Unmanaged<CFArray>?
    typealias CopySpacesForWindowsFunction =
        @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    typealias MoveWindowsToManagedSpaceFunction =
        @convention(c) (Int32, CFArray, UInt64) -> Void
    typealias SetSpaceCompatibilityIDFunction =
        @convention(c) (Int32, UInt64, Int32) -> Int32
    typealias SetWindowListWorkspaceFunction = @convention(c) (
        Int32,
        UnsafeMutablePointer<CGWindowID>,
        Int32,
        Int32
    ) -> Int32
    typealias AXWindowIDFunction = @convention(c) (
        AXUIElement,
        UnsafeMutablePointer<CGWindowID>
    ) -> AXError

    let connection: Int32
    let copyManagedDisplaySpaces: CopyManagedDisplaySpacesFunction
    let copySpacesForWindows: CopySpacesForWindowsFunction
    let moveWindowsToManagedSpace: MoveWindowsToManagedSpaceFunction
    let setSpaceCompatibilityID: SetSpaceCompatibilityIDFunction?
    let setWindowListWorkspace: SetWindowListWorkspaceFunction?
    let copyWindowID: AXWindowIDFunction

    static func load() -> SkyLightWindowSpaceAPI? {
        guard let handle = dlopen(nil, RTLD_NOW),
              let connectionSymbol = symbol(
                  named: ["SLSMainConnectionID", "CGSMainConnectionID", "_CGSDefaultConnection"],
                  handle: handle
              ),
              let copyManagedSpacesSymbol = symbol(
                  named: ["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"],
                  handle: handle
              ),
              let copyWindowSpacesSymbol = symbol(
                  named: ["SLSCopySpacesForWindows", "CGSCopySpacesForWindows"],
                  handle: handle
              ),
              let moveWindowsSymbol = symbol(
                  named: ["SLSMoveWindowsToManagedSpace", "CGSMoveWindowsToManagedSpace"],
                  handle: handle
              ),
              let copyWindowIDSymbol = symbol(
                  named: ["_AXUIElementGetWindow"],
                  handle: handle
              )
        else {
            return nil
        }

        let connectionFunction = unsafeBitCast(
            connectionSymbol,
            to: MainConnectionFunction.self
        )
        return SkyLightWindowSpaceAPI(
            connection: connectionFunction(),
            copyManagedDisplaySpaces: unsafeBitCast(
                copyManagedSpacesSymbol,
                to: CopyManagedDisplaySpacesFunction.self
            ),
            copySpacesForWindows: unsafeBitCast(
                copyWindowSpacesSymbol,
                to: CopySpacesForWindowsFunction.self
            ),
            moveWindowsToManagedSpace: unsafeBitCast(
                moveWindowsSymbol,
                to: MoveWindowsToManagedSpaceFunction.self
            ),
            setSpaceCompatibilityID: symbol(
                named: ["SLSSpaceSetCompatID", "CGSSpaceSetCompatID"],
                handle: handle
            ).map {
                unsafeBitCast($0, to: SetSpaceCompatibilityIDFunction.self)
            },
            setWindowListWorkspace: symbol(
                named: ["SLSSetWindowListWorkspace", "CGSSetWindowListWorkspace"],
                handle: handle
            ).map {
                unsafeBitCast($0, to: SetWindowListWorkspaceFunction.self)
            },
            copyWindowID: unsafeBitCast(
                copyWindowIDSymbol,
                to: AXWindowIDFunction.self
            )
        )
    }

    private static func symbol(
        named names: [String],
        handle: UnsafeMutableRawPointer
    ) -> UnsafeMutableRawPointer? {
        names.lazy.compactMap { dlsym(handle, $0) }.first
    }
}
