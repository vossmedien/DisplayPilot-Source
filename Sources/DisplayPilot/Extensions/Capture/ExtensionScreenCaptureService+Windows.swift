import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

extension ExtensionScreenCaptureService {
    func selectionWindows() async throws -> [ScreenSelectionWindowTarget] {
        try validateCaptureAccess()
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try validateCaptureAccess()
        let selectable = Set(content.windows.filter {
            $0.windowLayer == 0
        }.map(\.windowID))
        // WindowServer order determines the frontmost window at overlapping points.
        return CGWindowInfo.snapshot().compactMap { window in
            guard selectable.contains(window.windowID), window.frame.width > 1, window.frame.height > 1 else { return nil }
            return ScreenSelectionWindowTarget(
                windowID: window.windowID, processIdentifier: window.processIdentifier, frame: window.frame
            )
        }
    }

    func capture(window target: ScreenSelectionWindowTarget) async throws -> CGImage {
        try validateCaptureAccess()
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try validateCaptureAccess()
        guard let window = content.windows.first(where: {
            $0.windowID == target.windowID &&
                $0.owningApplication?.processID == target.processIdentifier &&
                $0.windowLayer == 0
        }) else { throw ExtensionScreenCaptureError.displayUnavailable }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = max(CGFloat(filter.pointPixelScale), 1)
        let rect = filter.contentRect
        guard !rect.isNull, !rect.isInfinite, rect.width > 0, rect.height > 0 else {
            throw ExtensionScreenCaptureError.invalidRegion
        }
        let width = max(Int((rect.width * scale).rounded(.up)), 1)
        let height = max(Int((rect.height * scale).rounded(.up)), 1)
        guard width <= Self.maximumPixelCount / height else { throw ExtensionScreenCaptureError.regionTooLarge }
        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.ignoreGlobalClipSingleWindow = true
        configuration.captureResolution = .best
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        try validateCaptureAccess()
        return image
    }
}
