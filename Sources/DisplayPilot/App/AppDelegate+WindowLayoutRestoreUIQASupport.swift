import AppKit
import ApplicationServices
import Foundation

extension AppDelegate {
    static let windowLayoutUIQATextEditBundleID = "com.apple.TextEdit"

    func currentDisplaySnapshot() -> DisplaySnapshot {
        store?.snapshot ?? .empty
    }

    func builtInScreen() -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let displayID = screen.displayDirectID else { return false }
            return CGDisplayIsBuiltin(displayID) != 0
        } ?? NSScreen.screens.first
    }

    func layoutUIQATargetFrames(in visibleFrame: CGRect) -> [CGRect] {
        let width = min(520, visibleFrame.width * 0.4)
        let height = min(340, visibleFrame.height * 0.4)
        return [
            CGRect(x: visibleFrame.minX + 80, y: visibleFrame.minY + 80, width: width, height: height),
            CGRect(
                x: visibleFrame.minX + 80 + width + 40,
                y: visibleFrame.minY + 80,
                width: width,
                height: height
            )
        ]
    }

    func layoutUIQAOffsetFrame(_ frame: CGRect, offset: CGFloat) -> CGRect {
        CGRect(
            x: frame.minX + offset,
            y: frame.minY + offset,
            width: frame.width,
            height: frame.height
        )
    }

    func writeWindowLayoutUIQATestDocuments(in directory: URL) -> [URL]? {
        do {
            return try ["QA-Fenster-Alpha.txt", "QA-Fenster-Beta.txt"].map { name in
                let url = directory.appendingPathComponent(name)
                try "Erfundener Testinhalt für die Layout-Wiederherstellung.\n"
                    .write(to: url, atomically: true, encoding: .utf8)
                return url
            }
        } catch {
            logger.error("Internal window layout UI QA could not write test documents")
            return nil
        }
    }

    func openWindowLayoutUIQATestDocuments(_ urls: [URL]) -> Bool {
        guard let applicationURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: Self.windowLayoutUIQATextEditBundleID
        ) else { return false }
        NSWorkspace.shared.open(
            urls,
            withApplicationAt: applicationURL,
            configuration: NSWorkspace.OpenConfiguration()
        ) { _, error in
            if error != nil {
                DisplayPilotLog.windows.error("Internal window layout UI QA open failed")
            }
        }
        return true
    }

    func awaitWindowLayoutUIQATestWindows(
        titleHashes: [String],
        expectedCount: Int
    ) async -> [UIQATestWindow]? {
        let service = WindowRecoveryService.shared
        for _ in 0..<200 {
            try? await Task.sleep(for: .milliseconds(50))
            guard let app = NSRunningApplication
                .runningApplications(withBundleIdentifier: Self.windowLayoutUIQATextEditBundleID)
                .first
            else { continue }
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            let windows = service.copyWindows(from: appElement)
            var matches: [UIQATestWindow] = []
            for hash in titleHashes {
                guard let element = windows.first(where: { window in
                    service.copyString(window, attribute: kAXTitleAttribute)
                        .map(WindowRecoveryService.stableTitleHash(_:)) == hash
                }) else { continue }
                matches.append(UIQATestWindow(element: element, titleHash: hash))
            }
            if matches.count == expectedCount {
                return matches
            }
        }
        return nil
    }

    func windowFrame(_ element: AXUIElement) -> CGRect? {
        WindowRecoveryService.shared.frame(of: element)
    }

    func framesMatch(_ observed: [CGRect], _ expected: [CGRect], tolerance: CGFloat = 6) -> Bool {
        guard observed.count == expected.count else { return false }
        for (lhs, rhs) in zip(observed, expected) {
            guard abs(lhs.minX - rhs.minX) <= tolerance,
                  abs(lhs.minY - rhs.minY) <= tolerance,
                  abs(lhs.width - rhs.width) <= tolerance,
                  abs(lhs.height - rhs.height) <= tolerance
            else { return false }
        }
        return true
    }

    func moveWindowLayoutUIQATestWindow(
        _ window: UIQATestWindow,
        to frame: CGRect
    ) {
        var origin = frame.origin
        var size = frame.size
        if let positionValue = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(
                window.element,
                kAXPositionAttribute as CFString,
                positionValue
            )
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(
                window.element,
                kAXSizeAttribute as CFString,
                sizeValue
            )
        }
    }

    func cleanupWindowLayoutUIQA(textEditWasRunning: Bool) {        guard !textEditWasRunning else { return }
        for app in NSRunningApplication.runningApplications(
            withBundleIdentifier: Self.windowLayoutUIQATextEditBundleID
        ) {
            app.terminate()
        }
    }

    func finishWindowLayoutRestoreUIQA(
        _ receipt: WindowLayoutAutoRestoreUIQAReceipt,
        mode: DisplayPilotUIQAMode,
        exitCode: Int32
    ) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(receipt).write(
                to: mode.rootDirectory
                    .appendingPathComponent("window-layout-auto-restore-v1.json"),
                options: .atomic
            )
        } catch {
            logger.error("Internal window layout UI QA receipt failed")
        }
        exit(exitCode)
    }
}

struct WindowLayoutAutoRestoreUIQAReceipt: Codable {
    var schemaVersion = 1
    var action = "auto-restore"
    var succeeded = false
    var permissionAvailable = false
    var topologyBound = false
    var reusedPersistedLayout = false
    var targetWindowCount = 0
    var matchedWindowCount = 0
    var framesMatched = false
    var observedFrames: [CodableRect] = []
    var targetFrames: [CodableRect] = []
    var restoredWindows = 0
    var missingWindows = 0
    var minimizedWindows = 0
    var outcomeStatus: String?
    var message = ""
}

struct UIQATestWindow {
    let element: AXUIElement
    let titleHash: String
}
