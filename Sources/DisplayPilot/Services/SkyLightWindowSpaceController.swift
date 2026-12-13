import ApplicationServices
import CoreGraphics
import DisplayPilotPrivateBridge
import Foundation

@MainActor
final class SkyLightWindowSpaceController: WindowSpaceControlling {
    private let api: SkyLightWindowSpaceAPI?
    private let clock: ContinuousClock
    private var cachedTopology: (capturedAt: ContinuousClock.Instant, topology: WindowSpaceTopology)?
    private let topologyCacheLifetime: Duration = .milliseconds(500)

    init(clock: ContinuousClock = ContinuousClock()) {
        self.clock = clock
        api = SkyLightWindowSpaceAPI.load()
    }

    var isAvailable: Bool {
        api != nil
    }

    func availableSpaces() -> [WindowSpaceReference] {
        currentTopology()?.userSpaceReferences ?? []
    }

    func windowID(for window: AXUIElement) -> CGWindowID? {
        guard let api else {
            return nil
        }

        var windowID = CGWindowID()
        guard api.copyWindowID(window, &windowID) == .success, windowID != 0 else {
            return nil
        }
        return windowID
    }

    func spaceReference(for windowID: CGWindowID) -> WindowSpaceReference? {
        guard let topology = currentTopology(),
              let managedSpaceIDs = managedSpaceIDs(for: windowID)
        else {
            return nil
        }

        return topology.reference(forManagedSpaceIDs: managedSpaceIDs)
    }

    func restore(
        windowID: CGWindowID,
        to reference: WindowSpaceReference
    ) -> WindowSpaceRestoreOutcome {
        guard let api else {
            return .unsupported
        }
        guard !reference.isOnAllSpaces else {
            return .unchanged
        }
        guard let targetSpace = currentTopology(forceRefresh: true)?.resolve(reference) else {
            return .targetUnavailable
        }
        guard targetSpace.kind == .user else {
            return .unsupported
        }
        if managedSpaceIDs(for: windowID)?.contains(targetSpace.managedSpaceID) == true {
            return .unchanged
        }

        if DPBridgedWindowSpaceMoveIsAvailable() {
            guard DPPerformBridgedWindowSpaceMove(
                windowID,
                targetSpace.managedSpaceID
            ) else {
                return .failed
            }
        } else if #available(macOS 14.5, *) {
            guard let setSpaceCompatibilityID = api.setSpaceCompatibilityID,
                  let setWindowListWorkspace = api.setWindowListWorkspace
            else {
                return .unsupported
            }

            let compatibilityWorkspace = Int32(bitPattern: 0x7961_6265)
            _ = setSpaceCompatibilityID(
                api.connection,
                targetSpace.managedSpaceID,
                compatibilityWorkspace
            )
            defer {
                _ = setSpaceCompatibilityID(
                    api.connection,
                    targetSpace.managedSpaceID,
                    0
                )
            }

            var mutableWindowID = windowID
            _ = setWindowListWorkspace(
                api.connection,
                &mutableWindowID,
                1,
                compatibilityWorkspace
            )
        } else {
            api.moveWindowsToManagedSpace(
                api.connection,
                [NSNumber(value: windowID)] as CFArray,
                targetSpace.managedSpaceID
            )
        }

        for attempt in 0..<5 {
            if managedSpaceIDs(for: windowID)?.contains(targetSpace.managedSpaceID) == true {
                return .moved
            }
            if attempt < 4 {
                // Space moves settle asynchronously in WindowServer. A bounded
                // readback prevents a successful private-API call from being
                // reported as a restored assignment when the window did not move.
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        return .failed
    }

    func currentTopology(forceRefresh: Bool = false) -> WindowSpaceTopology? {
        let now = clock.now
        if !forceRefresh,
           let cachedTopology,
           now <= cachedTopology.capturedAt.advanced(by: topologyCacheLifetime) {
            return cachedTopology.topology
        }

        guard let api,
              let rawSpaces = api.copyManagedDisplaySpaces(api.connection)?.takeRetainedValue()
        else {
            return nil
        }

        let topology = Self.topology(from: rawSpaces)
        cachedTopology = (now, topology)
        return topology
    }

    nonisolated static func topology(from rawDisplaySpaces: CFArray) -> WindowSpaceTopology {
        SkyLightWindowSpaceTopologyParser.topology(from: rawDisplaySpaces)
    }

    private func managedSpaceIDs(for windowID: CGWindowID) -> [UInt64]? {
        guard let api,
              let rawSpaceIDs = api.copySpacesForWindows(
                  api.connection,
                  0x7,
                  [NSNumber(value: windowID)] as CFArray
              )?.takeRetainedValue()
        else {
            return nil
        }

        return (rawSpaceIDs as? [NSNumber])?.map(\.uint64Value)
    }
}
