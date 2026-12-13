import AppKit
import ApplicationServices
import Foundation

extension WindowRecoveryService {
    struct WindowCandidate {
        let window: AXUIElement
        let titleHash: String?
        let appWindowSlotIndex: Int
        let isMinimized: Bool
    }

    func windowCandidatesByBundleIdentifier() -> [String: [WindowCandidate]] {
        Dictionary(
            grouping: NSWorkspace.shared.runningApplications.flatMap { app -> [(String, WindowCandidate)] in
                guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                      app.activationPolicy == .regular || app.activationPolicy == .accessory,
                      let bundleIdentifier = app.bundleIdentifier
                else {
                    return []
                }

                let appElement = AXUIElementCreateApplication(app.processIdentifier)
                let allWindows = copyWindows(from: appElement)
                // The saved slot index counts placeable windows only, exactly
                // like the capture side. Minimized windows keep their state and
                // are matched by title so they can be reported honestly.
                let placeableWindows = allWindows
                    .filter { !isMinimized($0) && frame(of: $0) != nil }
                let minimizedWindows = allWindows
                    .filter { isMinimized($0) }

                let placeable = placeableWindows.enumerated().map { index, window in
                    let titleHash = copyString(window, attribute: kAXTitleAttribute)
                        .map(Self.stableTitleHash(_:))
                    return (
                        bundleIdentifier,
                        WindowCandidate(
                            window: window,
                            titleHash: titleHash,
                            appWindowSlotIndex: index,
                            isMinimized: false
                        )
                    )
                }
                let minimized = minimizedWindows.map { window in
                    let titleHash = copyString(window, attribute: kAXTitleAttribute)
                        .map(Self.stableTitleHash(_:))
                    return (
                        bundleIdentifier,
                        WindowCandidate(
                            window: window,
                            titleHash: titleHash,
                            appWindowSlotIndex: -1,
                            isMinimized: true
                        )
                    )
                }

                // Minimized windows must not consume a saved slot index.
                return placeable + minimized
            },
            by: \.0
        )
        .mapValues { pairs in pairs.map(\.1) }
    }

    func matchingWindowCandidateIndex(
        for item: WindowLayoutItem,
        in candidates: [WindowCandidate]
    ) -> Int? {
        WindowLayoutWindowMatcher.matchingIndex(
            for: item,
            in: candidates.map {
                WindowLayoutMatchCandidate(
                    titleHash: $0.titleHash,
                    appWindowSlotIndex: $0.appWindowSlotIndex
                )
            }
        )
    }
}
