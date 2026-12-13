import AppKit
import Foundation

@MainActor
enum ScrollingScreenshotTargetActivator {
    static func activate(
        _ application: NSRunningApplication,
        settlingMilliseconds: Int = 0
    ) async -> Bool {
        guard !Task.isCancelled, !application.isTerminated else { return false }
        application.unhide()
        await Task.yield()
        guard !Task.isCancelled, !application.isTerminated else { return false }

        let currentApplication = NSRunningApplication.current
        NSApp.yieldActivation(to: application)

        for _ in 0..<10 {
            guard !Task.isCancelled, !application.isTerminated else { return false }
            if !application.isActive {
                let accepted = application.activate(
                    from: currentApplication,
                    options: []
                )
                if !accepted {
                    _ = application.activate(options: [])
                }
            }
            if application.isActive {
                if settlingMilliseconds > 0 {
                    do {
                        try await Task.sleep(for: .milliseconds(settlingMilliseconds))
                    } catch {
                        return false
                    }
                }
                return !Task.isCancelled && !application.isTerminated && application.isActive
            }
            do {
                try await Task.sleep(for: .milliseconds(30))
            } catch {
                return false
            }
        }
        DisplayPilotLog.screenshot.notice("Screenshot target did not become active")
        return false
    }
}
