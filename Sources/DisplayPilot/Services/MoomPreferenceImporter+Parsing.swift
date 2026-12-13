import AppKit
import CryptoKit
import Foundation

extension MoomPreferenceImporter {
    struct SnapshotParseResult {
        var snapshots: [WindowLayoutSnapshot]
        var skippedWindowCount: Int
    }

    static func customControls(in domain: [String: Any]) -> [[String: Any]] {
        guard let controls = domain["Custom Controls"] as? [Any] else {
            return []
        }

        return controls.compactMap { $0 as? [String: Any] }
    }

    static func snapPresets(from controls: [[String: Any]]) -> [WindowSnapPreset] {
        controls.enumerated().compactMap { index, control in
            guard let relativeFrame = parseRect(control["Relative Frame"]),
                  isUsableRelativeRect(relativeFrame)
            else {
                return nil
            }

            return WindowSnapPreset(
                name: controlTitle(in: control, fallbackIndex: index),
                normalizedFrame: CodableRect(
                    x: relativeFrame.origin.x,
                    y: relativeFrame.origin.y,
                    width: relativeFrame.size.width,
                    height: relativeFrame.size.height
                )
            )
            .normalized()
        }
    }

    static func layoutSnapshots(from controls: [[String: Any]]) -> SnapshotParseResult {
        var snapshots: [WindowLayoutSnapshot] = []
        var skippedWindowCount = 0

        for (index, control) in controls.enumerated() {
            let windows = snapshotWindows(in: control)
            guard !windows.isEmpty else {
                continue
            }

            var items: [WindowLayoutItem] = []
            for window in windows {
                if let item = layoutItem(from: window) {
                    items.append(item)
                } else {
                    skippedWindowCount += 1
                }
            }

            guard !items.isEmpty else {
                continue
            }

            snapshots.append(
                WindowLayoutSnapshot(
                    name: snapshotTitle(in: control, fallbackIndex: index),
                    windows: items,
                    isProtected: false
                )
            )
        }

        return SnapshotParseResult(snapshots: snapshots, skippedWindowCount: skippedWindowCount)
    }

    static func snapshotWindows(in control: [String: Any]) -> [[String: Any]] {
        guard let snapshot = control["Snapshot"] as? [Any] else {
            return []
        }

        return snapshot.compactMap { $0 as? [String: Any] }
    }

    static func layoutItem(from window: [String: Any]) -> WindowLayoutItem? {
        guard
            let bundleIdentifier = cleanString(window["Bundle Identifier"]),
            !bundleIdentifier.isEmpty,
            let windowFrame = parseRect(window["Window Frame"]),
            let screenFrame = parseRect(window["Available Screen Frame"]) ?? parseRect(window["Screen Frame"]),
            isUsableScreenRect(screenFrame),
            isUsableWindowRect(windowFrame)
        else {
            return nil
        }

        let title = cleanString(window["Window Title"])

        return WindowLayoutItem(
            appBundleIdentifier: bundleIdentifier,
            appName: cleanString(window["Application Name"]),
            windowTitle: title,
            titleHash: title.map(stableTitleHash),
            normalizedFrame: normalizedWindowFrame(windowFrame, in: screenFrame),
            displayID: nil,
            restorationPolicy: .restoreClosestDisplay
        )
    }
}
