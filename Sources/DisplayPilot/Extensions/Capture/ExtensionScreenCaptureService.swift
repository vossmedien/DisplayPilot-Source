import CoreGraphics
import CoreImage
import Foundation
import ScreenCaptureKit

protocol ExtensionScreenCaptureSessionSecuring: Sendable {
    func suspendForSessionSecurity() async
    func resumeAfterSessionSecurity() async -> Bool
}

actor ExtensionScreenCaptureService: ExtensionLiveScreenCapturing,
    ExtensionColorScreenCapturing,
    ExtensionScreenCaptureSessionSecuring,
    ExtensionWindowScreenCapturing {
    static let maximumPixelCount = 50_000_000
    private static let cacheTTL: Duration = .seconds(5)
    static let liveCaptureViewportSide: CGFloat = 192

    private let permissionChecker: any PermissionChecking
    private var cachedDisplays: [CGDirectDisplayID: SCDisplay] = [:]
    private var cachedAt: ContinuousClock.Instant?
    private var liveSession: ExtensionLiveScreenCaptureSession?
    private var isSessionSecuritySuspended = false
    private let liveContext = CIContext(options: [
        .cacheIntermediates: false,
        .useSoftwareRenderer: false
    ])

    init(permissionChecker: any PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
    }

    func capture(rect: CGRect, displayID: CGDirectDisplayID) async throws -> CGImage {
        try await capture(
            rect: rect,
            displayID: displayID,
            configuration: SCStreamConfiguration()
        )
    }

    func validateCaptureAccess() throws {
        guard !isSessionSecuritySuspended,
              permissionChecker.isScreenRecordingTrusted(prompt: false) else {
            throw ExtensionScreenCaptureError.screenRecordingPermissionRequired
        }
        try Task.checkCancellation()
    }

    func captureColor(rect: CGRect, displayID: CGDirectDisplayID) async throws -> CGImage {
        try await capture(
            rect: rect,
            displayID: displayID,
            configuration: Self.colorScreenshotConfiguration()
        )
    }

    static func colorScreenshotConfiguration() -> SCStreamConfiguration {
        SCStreamConfiguration(preset: .captureHDRScreenshotLocalDisplay)
    }

    private func capture(
        rect: CGRect,
        displayID: CGDirectDisplayID,
        configuration: SCStreamConfiguration
    ) async throws -> CGImage {
        let interval = DisplayPilotPerformanceTracer.begin("Extension-Capture", budgetMilliseconds: 400)
        defer { DisplayPilotPerformanceTracer.end(interval) }
        try validateCaptureAccess()
        guard !rect.isNull, !rect.isInfinite, rect.width >= 1, rect.height >= 1 else {
            throw ExtensionScreenCaptureError.invalidRegion
        }
        guard let display = try await displays()[displayID] else {
            throw ExtensionScreenCaptureError.displayUnavailable
        }

        let displayBounds = CGDisplayBounds(displayID)
        let clipped = rect.standardized.intersection(displayBounds)
        guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else {
            throw ExtensionScreenCaptureError.invalidRegion
        }
        let filter = try await contentFilter(for: display)
        let scale = max(Double(filter.pointPixelScale), 1)
        let pixelWidth = max(Int((clipped.width * scale).rounded(.up)), 1)
        let pixelHeight = max(Int((clipped.height * scale).rounded(.up)), 1)
        guard pixelWidth <= Self.maximumPixelCount / pixelHeight else {
            throw ExtensionScreenCaptureError.regionTooLarge
        }

        configuration.sourceRect = CGRect(
            x: clipped.minX - displayBounds.minX,
            y: clipped.minY - displayBounds.minY,
            width: clipped.width,
            height: clipped.height
        )
        configuration.width = pixelWidth
        configuration.height = pixelHeight
        configuration.showsCursor = false
        configuration.capturesAudio = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        try validateCaptureAccess()
        return image
    }

    func beginLiveCapture(displayID: CGDirectDisplayID) async throws {
        guard !isSessionSecuritySuspended,
              permissionChecker.isScreenRecordingTrusted(prompt: false) else {
            throw ExtensionScreenCaptureError.screenRecordingPermissionRequired
        }
        guard let display = try await displays()[displayID] else {
            throw ExtensionScreenCaptureError.displayUnavailable
        }
        let bounds = CGDisplayBounds(displayID)
        let center = CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
        try await ensureLiveSession(display: display, requestedRect: center)
    }

    func captureLatest(rect: CGRect, displayID: CGDirectDisplayID) async throws -> CGImage {
        guard !isSessionSecuritySuspended,
              permissionChecker.isScreenRecordingTrusted(prompt: false) else {
            throw ExtensionScreenCaptureError.screenRecordingPermissionRequired
        }
        guard let display = try await displays()[displayID] else {
            throw ExtensionScreenCaptureError.displayUnavailable
        }
        let displayBounds = CGDisplayBounds(displayID)
        let clipped = rect.standardized.intersection(displayBounds)
        guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else {
            throw ExtensionScreenCaptureError.invalidRegion
        }
        try await ensureLiveSession(display: display, requestedRect: clipped)
        guard let session = liveSession, session.displayID == displayID else {
            throw ExtensionScreenCaptureError.displayUnavailable
        }

        let frame: ExtensionScreenFrame
        if session.captureRect.contains(clipped) {
            frame = try await session.nextFrame()
        } else {
            let viewport = Self.liveCaptureViewport(containing: clipped, within: displayBounds)
            frame = try await session.updateCaptureRect(viewport)
        }
        let pixelSize = CGSize(
            width: CVPixelBufferGetWidth(frame.pixelBuffer),
            height: CVPixelBufferGetHeight(frame.pixelBuffer)
        )
        let cropRect = Self.liveCaptureCropRect(
            requestedRect: clipped,
            captureRect: session.captureRect,
            pixelSize: pixelSize
        )
        guard !cropRect.isNull,
              let image = liveContext.createCGImage(CIImage(cvPixelBuffer: frame.pixelBuffer), from: cropRect)
        else {
            throw ExtensionScreenCaptureError.invalidRegion
        }
        return image
    }

    func endLiveCapture() async {
        guard let session = liveSession else { return }
        liveSession = nil
        Task.detached(priority: .utility) {
            await session.stop()
        }
    }

    func invalidateCache() {
        cachedDisplays.removeAll()
        cachedAt = nil
    }

    func suspendForSessionSecurity() async {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        await endLiveCapture()
        invalidateCache()
    }

    func resumeAfterSessionSecurity() async -> Bool {
        guard isSessionSecuritySuspended,
              permissionChecker.isScreenRecordingTrusted(prompt: false) else { return false }
        isSessionSecuritySuspended = false
        return true
    }

    private func contentFilter(for display: SCDisplay) async throws -> SCContentFilter {
        // Refresh windows independently of the display cache: overlays may have
        // appeared since the previous capture. Normal app windows remain visible;
        // our floating panels (including the protected Shelf) stay excluded.
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try validateCaptureAccess()
        let excludedWindows = content.windows.filter {
            $0.owningApplication?.processID == getpid() && $0.windowLayer != 0
        }
        return SCContentFilter(display: display, excludingWindows: excludedWindows)
    }

    private func ensureLiveSession(display: SCDisplay, requestedRect: CGRect) async throws {
        if liveSession?.displayID == display.displayID { return }
        let filter = try await contentFilter(for: display)
        // A concurrent sample may have started the stream while windows loaded.
        if liveSession?.displayID == display.displayID { return }
        await endLiveCapture()
        let viewport = Self.liveCaptureViewport(
            containing: requestedRect,
            within: CGDisplayBounds(display.displayID)
        )
        let session = try ExtensionLiveScreenCaptureSession(
            display: display,
            filter: filter,
            captureRect: viewport
        )
        liveSession = session
        do {
            try await session.start()
        } catch {
            liveSession = nil
            Task.detached(priority: .utility) {
                await session.stop()
            }
            throw error
        }
    }

    private func displays() async throws -> [CGDirectDisplayID: SCDisplay] {
        if let cachedAt,
           cachedAt.duration(to: .now) < Self.cacheTTL,
           !cachedDisplays.isEmpty {
            return cachedDisplays
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        cachedDisplays = Dictionary(uniqueKeysWithValues: content.displays.map { ($0.displayID, $0) })
        cachedAt = .now
        return cachedDisplays
    }
}
