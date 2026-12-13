import CoreGraphics
import Foundation

extension NativeDisplayClient {
    func activeExternalDisplayIDs(
        for scope: DisplayWorkspaceScope,
        onlineDisplays: [CGDirectDisplayID],
        knownTargets: [ManagedExternalDisplay: DisplayTarget]
    ) -> Set<CGDirectDisplayID> {
        let builtInID = builtInDisplayID(in: onlineDisplays)
        let externalIDs = Set(onlineDisplays.filter { $0 != builtInID })

        switch scope {
        case .builtInOnly:
            return []
        case .all:
            return externalIDs
        case .builtInAndLG:
            return knownTargets[.lg].map { Set([$0.id]) } ?? []
        case .builtInAndUltrawide:
            return knownTargets[.ultrawide].map { Set([$0.id]) } ?? []
        }
    }

    func activeExternalDisplayIDs(
        for selection: DisplaySelection,
        onlineDisplays: [CGDirectDisplayID]
    ) -> Set<CGDirectDisplayID> {
        let builtInID = builtInDisplayID(in: onlineDisplays)

        return Set(onlineDisplays.filter { displayID in
            guard displayID != builtInID else {
                return false
            }

            return selection.activeDisplayKeys.contains(
                DisplayConnection.key(displayID: displayID, persistentID: persistentID(for: displayID))
            )
        })
    }
}
