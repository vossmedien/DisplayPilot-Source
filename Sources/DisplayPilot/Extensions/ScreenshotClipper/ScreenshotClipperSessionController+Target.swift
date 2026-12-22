@preconcurrency import ScreenCaptureKit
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

extension ScreenshotClipperSessionController {
    func chooseMode() throws -> ScreenshotCaptureMode {
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 360, height: 28), pullsDown: false)
        picker.addItems(withTitles: ScreenshotCaptureMode.allCases.map(\.title))
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.string("screenshot.capture.choose.title", "Screenshot aufnehmen")
        alert.informativeText = L10n.string(
            "screenshot.capture.choose.detail",
            "Wähle die Quelle. Vor Clipboard oder Datei erscheint immer eine lokale Vorschau."
        )
        alert.accessoryView = picker
        alert.addButton(withTitle: L10n.string("common.continue", "Fortfahren"))
        alert.addButton(withTitle: L10n.string("common.cancel", "Abbrechen"))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn,
              ScreenshotCaptureMode.allCases.indices.contains(picker.indexOfSelectedItem)
        else { throw ScreenSelectionError.cancelled }
        return ScreenshotCaptureMode.allCases[picker.indexOfSelectedItem]
    }

    func capture(_ selection: RecorderContentSelection) async throws -> CGImage {
        let configuration = SCStreamConfiguration()
        let rect = selection.filter.contentRect
        let scale = max(CGFloat(selection.filter.pointPixelScale), 1)
        let width = max(Int((rect.width * scale).rounded()), 1)
        let height = max(Int((rect.height * scale).rounded()), 1)
        guard width <= ScreenshotEditorRenderer.maximumOutputPixels / height else {
            throw ScreenshotEditorRendererError.outputTooLarge
        }
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.capturesAudio = false
        return try await SCScreenshotManager.captureImage(
            contentFilter: selection.filter,
            configuration: configuration
        )
    }
}
