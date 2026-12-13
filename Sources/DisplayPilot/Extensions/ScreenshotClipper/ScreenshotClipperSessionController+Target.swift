import AppKit
import Foundation

@MainActor
extension ScreenshotClipperSessionController {
    func prepareTargetApplication(
        _ application: NSRunningApplication?,
        isAuthoritative: Bool = false
    ) {
        if isAuthoritative {
            preparedTargetApplication = application.flatMap { candidate in
                guard candidate.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                      !candidate.isTerminated
                else { return nil }
                return candidate
            }
            preparedTargetIsAuthoritative = true
            DisplayPilotLog.screenshot.debug("Prepared authoritative screenshot target")
            return
        }
        if preparedTargetIsAuthoritative {
            DisplayPilotLog.screenshot.debug("Preserved authoritative screenshot target")
            return
        }
        guard let application,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !application.isTerminated
        else { return }
        preparedTargetApplication = application
        preparedTargetIsAuthoritative = false
        DisplayPilotLog.screenshot.debug("Prepared screenshot target source=external")
    }

    func captureTargetApplication() -> NSRunningApplication? {
        if preparedTargetIsAuthoritative {
            guard let preparedTargetApplication,
                  !preparedTargetApplication.isTerminated
            else {
                DisplayPilotLog.screenshot.notice("Authoritative screenshot target unavailable")
                return nil
            }
            DisplayPilotLog.screenshot.info("Selected screenshot target source=authoritative")
            return preparedTargetApplication
        }
        if let application = NSWorkspace.shared.frontmostApplication,
           application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
           !application.isTerminated {
            preparedTargetApplication = application
            preparedTargetIsAuthoritative = false
            DisplayPilotLog.screenshot.info("Selected screenshot target source=frontmost")
            return application
        }
        guard let preparedTargetApplication,
              !preparedTargetApplication.isTerminated
        else {
            self.preparedTargetApplication = nil
            preparedTargetIsAuthoritative = false
            DisplayPilotLog.screenshot.notice("Screenshot target unavailable")
            return nil
        }
        DisplayPilotLog.screenshot.info("Selected screenshot target source=prepared")
        return preparedTargetApplication
    }
}
