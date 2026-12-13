import AppKit
import CoreGraphics
import OSLog
import ScreenCaptureKit

enum WindowSwitcherPreviewWindowResolver {
    enum Resolution {
        case matched(SCWindow)
        case unavailable(WindowSwitcherPreviewFallbackReason)
    }

    private static let logger = Logger(
        subsystem: "de.vossmedien.DisplayPilot",
        category: "WindowSwitcherPreviewResolver"
    )

    nonisolated static func matchingWindow(
        for request: WindowSwitcherPreviewRequest,
        in windows: [SCWindow]
    ) -> SCWindow? {
        guard case .matched(let window) = resolveWindow(for: request, in: windows) else {
            return nil
        }
        return window
    }

    nonisolated static func resolveWindow(
        for request: WindowSwitcherPreviewRequest,
        in windows: [SCWindow]
    ) -> Resolution {
        guard request.windowID > 0,
              request.processIdentifier > 0,
              request.processGeneration > 0,
              normalized(request.bundleIdentifier) != nil
        else {
            logger.info("Preview resolver rejected unsupported-identity")
            return .unavailable(.captureUnsupported)
        }
        guard let window = windows.first(where: { $0.windowID == request.windowID }) else {
            logger.info("Preview resolver rejected missing-window-id")
            return .unavailable(.windowReferenceMissing)
        }
        guard let owner = window.owningApplication,
              owner.processID == request.processIdentifier
        else {
            logger.info("Preview resolver rejected owner-process")
            return .unavailable(.identityChanged)
        }
        guard normalized(owner.bundleIdentifier) == normalized(request.bundleIdentifier),
              normalized(request.bundleIdentifier) != nil
        else {
            logger.info("Preview resolver rejected owner-bundle")
            return .unavailable(.identityChanged)
        }
        guard requestStillMatchesRunningProcess(request) else {
            logger.info("Preview resolver rejected process-generation")
            return .unavailable(.identityChanged)
        }
        guard liveIdentityMatches(
            request: request,
            frame: window.frame,
            title: window.title
        ) else {
            logger.info("Preview resolver rejected window-fingerprint")
            return .unavailable(.identityChanged)
        }
        return .matched(window)
    }

    nonisolated static func liveIdentityMatches(
        request: WindowSwitcherPreviewRequest,
        frame: CGRect,
        title: String?
    ) -> Bool {
        let frameMatches = request.sourceFrame?.displayPilotApproxEquals(frame) == true
        let titleMatches = request.titleFingerprint ==
            WindowSwitcherPreviewRequest.captureTitleFingerprint(for: title)
        guard frameMatches, titleMatches else {
            // Never log titles, frames or other window content. These two
            // booleans are enough to diagnose cross-API identity drift safely.
            logger.info(
                "Preview fingerprint mismatch frameMatches=\(frameMatches, privacy: .public) titleMatches=\(titleMatches, privacy: .public)"
            )
            return false
        }
        return true
    }

    nonisolated static func requestStillMatchesRunningProcess(
        _ request: WindowSwitcherPreviewRequest
    ) -> Bool {
        guard let application = NSRunningApplication(
            processIdentifier: request.processIdentifier
        ) else { return false }
        guard request.processGeneration > 0,
              normalized(application.bundleIdentifier) == normalized(request.bundleIdentifier),
              normalized(request.bundleIdentifier) != nil
        else { return false }
        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        return WindowSwitcherProcessGenerationRegistry.shared.matches(
            descriptor: descriptor,
            generation: request.processGeneration
        )
    }

    nonisolated private static func normalized(_ value: String?) -> String? {
        guard let value = value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            !value.isEmpty
        else { return nil }
        return value
    }
}
