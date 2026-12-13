import AppKit
import CoreGraphics
import Foundation

@MainActor
final class WindowSwitcherFastIndexService: WindowSwitcherFastIndexing, WindowSwitcherFastIndexWorking {
    private let currentProcessID = ProcessInfo.processInfo.processIdentifier

    func fastIndexWindows() -> [WindowSwitcherItem] {
        Self.makeIndex(
            currentProcessID: currentProcessID,
            applications: Self.applicationSnapshots()
        )
    }

    nonisolated func fastIndexWindowsOffMain() async -> [WindowSwitcherItem] {
        let processID = currentProcessID
        let applications = await MainActor.run { Self.applicationSnapshots() }
        return await Task.detached(priority: .userInitiated) {
            Self.makeIndex(currentProcessID: processID, applications: applications)
        }.value
    }

    private static func applicationSnapshots() -> WindowSwitcherApplicationSnapshots {
        let applications = NSWorkspace.shared.runningApplications
        let descriptors = applications.map { application in
            WindowSwitcherProcessDescriptor(
                processIdentifier: application.processIdentifier,
                bundleIdentifier: application.bundleIdentifier,
                launchDate: application.launchDate
            )
        }
        let generations = WindowSwitcherProcessGenerationRegistry.shared.generations(
            for: descriptors
        )
        let running = applications.map { application in
            WindowSwitcherApplicationSnapshot(
                processIdentifier: application.processIdentifier,
                bundleIdentifier: application.bundleIdentifier,
                appName: application.localizedName,
                isHidden: application.isHidden,
                isEligible: application.activationPolicy == .regular || application.activationPolicy == .accessory,
                processGeneration: generations[application.processIdentifier] ?? 0
            )
        }
        return makeApplicationSnapshots(
            from: running,
            frontmostProcessIdentifier: NSWorkspace.shared.frontmostApplication?.processIdentifier
        )
    }

    static func makeApplicationSnapshots(
        from running: [WindowSwitcherApplicationSnapshot],
        frontmostProcessIdentifier: pid_t?
    ) -> WindowSwitcherApplicationSnapshots {
        let byProcessIdentifier = running.reduce(into: [pid_t: WindowSwitcherApplicationSnapshot]()) {
            snapshots, application in
            guard application.processIdentifier > 0 else {
                return
            }
            snapshots[application.processIdentifier] = application
        }
        let validFrontmostProcessIdentifier = frontmostProcessIdentifier.flatMap {
            $0 > 0 ? $0 : nil
        }

        return WindowSwitcherApplicationSnapshots(
            byProcessIdentifier: byProcessIdentifier,
            frontmostProcessIdentifier: validFrontmostProcessIdentifier
        )
    }

    nonisolated private static func makeIndex(
        currentProcessID: pid_t,
        applications: WindowSwitcherApplicationSnapshots
    ) -> [WindowSwitcherItem] {
        let displays = WindowSwitcherDisplaySnapshot.current()
        let windows = FastWindowInfo.snapshot().filter { window in
            window.processIdentifier != currentProcessID &&
                applications.byProcessIdentifier[window.processIdentifier]?.isEligible == true
        }

        return windows.enumerated().map { index, window in
            let application = applications.byProcessIdentifier[window.processIdentifier]
            let appName = application?.appName ??
                application?.bundleIdentifier ??
                L10n.string("windowSwitcher.unknownApp", "Unbekannte App")
            let title = WindowSwitcherWindowPresentationPolicy.normalizedTitle(window.title)

            return WindowSwitcherItem(
                id: "cg-\(window.windowID)",
                processIdentifier: window.processIdentifier,
                bundleIdentifier: application?.bundleIdentifier,
                processGeneration: application?.processGeneration ?? 0,
                appName: appName,
                windowTitle: title,
                windowID: window.windowID,
                displayID: displays.bestDisplayID(for: window.frame),
                frame: window.frame,
                isHidden: application?.isHidden ?? false,
                isFocusedWindow: window.processIdentifier == applications.frontmostProcessIdentifier && index == 0,
                isOnCurrentSpace: true
            )
        }
    }
}

struct WindowSwitcherApplicationSnapshots: Sendable {
    let byProcessIdentifier: [pid_t: WindowSwitcherApplicationSnapshot]
    let frontmostProcessIdentifier: pid_t?
}

struct WindowSwitcherApplicationSnapshot: Sendable {
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let appName: String?
    let isHidden: Bool
    let isEligible: Bool
    let processGeneration: UInt64

    init(
        processIdentifier: pid_t,
        bundleIdentifier: String?,
        appName: String?,
        isHidden: Bool,
        isEligible: Bool,
        processGeneration: UInt64 = 0
    ) {
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.isHidden = isHidden
        self.isEligible = isEligible
        self.processGeneration = processGeneration
    }
}

private struct WindowSwitcherDisplaySnapshot: Sendable {
    let id: String
    let bounds: CGRect

    static func current() -> [WindowSwitcherDisplaySnapshot] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return []
        }
        var displayIDs = Array(repeating: CGDirectDisplayID(), count: Int(count))
        guard CGGetActiveDisplayList(count, &displayIDs, &count) == .success else {
            return []
        }
        return displayIDs.prefix(Int(count)).compactMap { displayID in
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
                  let id = CFUUIDCreateString(nil, uuid) as String?
            else {
                return nil
            }
            return WindowSwitcherDisplaySnapshot(id: id, bounds: CGDisplayBounds(displayID))
        }
    }
}

private extension Array where Element == WindowSwitcherDisplaySnapshot {
    func bestDisplayID(for frame: CGRect) -> String? {
        self.max { lhs, rhs in
            lhs.bounds.intersectionArea(with: frame) < rhs.bounds.intersectionArea(with: frame)
        }?.id
    }
}

private extension CGRect {
    func intersectionArea(with other: CGRect) -> CGFloat {
        let value = intersection(other)
        return value.isNull || value.isEmpty ? 0 : value.width * value.height
    }
}

private struct FastWindowInfo {
    let windowID: CGWindowID
    let processIdentifier: pid_t
    let title: String
    let frame: CGRect

    static func snapshot() -> [FastWindowInfo] {
        guard let rawWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        return rawWindows.compactMap { dictionary in
            guard let windowNumber = dictionary[kCGWindowNumber as String] as? UInt32,
                  let ownerPID = dictionary[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = dictionary[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  WindowSwitcherWindowPresentationPolicy.includes(frame: frame)
            else {
                return nil
            }
            return FastWindowInfo(
                windowID: windowNumber,
                processIdentifier: ownerPID,
                title: dictionary[kCGWindowName as String] as? String ?? "",
                frame: frame
            )
        }
    }
}
