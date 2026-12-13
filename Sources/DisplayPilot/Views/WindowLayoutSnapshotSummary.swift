import Foundation

extension WindowLayoutSnapshot {
    var layoutAppCount: Int {
        Set(windows.map(\.appBundleIdentifier)).count
    }

    var layoutDisplayCount: Int {
        Set(windows.compactMap(\.displayID)).count
    }

    var layoutSpaceCount: Int {
        Set(
            windows
                .compactMap(\.spaceReference)
                .filter { !$0.isOnAllSpaces }
                .map(\.stableIdentifier)
        ).count
    }

    var dominantLayoutRestorationPolicyTitle: String {
        windows.isEmpty
            ? L10n.string("windows.layout.restorePolicy.empty", "Keine Fenster")
            : dominantLayoutRestorationPolicy.title
    }

    var dominantLayoutRestorationPolicy: WindowRestorationPolicy {
        let policies = windows.map(\.restorationPolicy)
        return WindowRestorationPolicy.allCases.max { lhs, rhs in
            policies.filter { $0 == lhs }.count < policies.filter { $0 == rhs }.count
        } ?? .restoreClosestDisplay
    }
}

extension String {
    var shortenedLayoutDisplayID: String {
        guard count > 8 else {
            return self
        }

        return String(prefix(4)) + "..." + String(suffix(4))
    }
}
