import AppKit
import CoreGraphics
import Foundation
import ImageIO

enum ScrollingScreenshotError: LocalizedError, Equatable {
    case accessibilityRequired
    case unsupportedView
    case cancelled
    case noOverlap
    case outputTooLarge
    case storageFailed
    case compositionFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityRequired:
            L10n.string("screenshot.scrolling.error.accessibility", "Scrolling-Aufnahmen benötigen Bedienungshilfen-Zugriff.")
        case .unsupportedView:
            L10n.string("screenshot.scrolling.error.unsupported", "Die ausgewählte Ansicht unterstützt kein geführtes seitenweises Scrollen.")
        case .cancelled:
            L10n.string("screenshot.scrolling.error.cancelled", "Scrolling-Aufnahme abgebrochen.")
        case .noOverlap:
            L10n.string("screenshot.scrolling.error.overlap", "Zwischen zwei Aufnahmen wurde keine verlässliche Überlappung gefunden.")
        case .outputTooLarge:
            L10n.string("screenshot.scrolling.error.size", "Die Aufnahme hat das sichere Größenlimit erreicht.")
        case .storageFailed, .compositionFailed:
            L10n.string("screenshot.scrolling.error.compose", "Die Scrolling-Aufnahme konnte nicht atomar zusammengesetzt werden.")
        }
    }
}

@MainActor
final class ScrollingScreenshotCaptureService {
    nonisolated private static let maximumFrames = 20
    nonisolated private static let maximumOutputPixels = 80_000_000
    private let screenCapture: any ExtensionScreenCapturing
    private let permissionChecker: any PermissionChecking
    private let encoder: ScreenshotPNGEncoder
    private let progressController: ScrollingScreenshotProgressController
    private let overlapDetector: ScrollingScreenshotOverlapDetector
    private let scrollDriver: ScrollingScreenshotAXScrollDriver
    private var cancellationToken: ScrollingScreenshotCancellationToken?

    init(
        screenCapture: any ExtensionScreenCapturing,
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        encoder: ScreenshotPNGEncoder = ScreenshotPNGEncoder(),
        progressController: ScrollingScreenshotProgressController = ScrollingScreenshotProgressController(),
        overlapDetector: ScrollingScreenshotOverlapDetector = ScrollingScreenshotOverlapDetector(),
        scrollDriver: ScrollingScreenshotAXScrollDriver = ScrollingScreenshotAXScrollDriver()
    ) {
        self.screenCapture = screenCapture
        self.permissionChecker = permissionChecker
        self.encoder = encoder
        self.progressController = progressController
        self.overlapDetector = overlapDetector
        self.scrollDriver = scrollDriver
    }

    func capture(
        selection: ScreenSelectionResult,
        targetApplication: NSRunningApplication?
    ) async throws -> CGImage {
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            throw ScrollingScreenshotError.accessibilityRequired
        }
        guard let targetApplication,
              targetApplication.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            DisplayPilotLog.screenshot.notice("Scrolling screenshot target unavailable")
            throw ScrollingScreenshotError.unsupportedView
        }
        guard await ScrollingScreenshotTargetActivator.activate(
            targetApplication,
            settlingMilliseconds: 80
        ) else {
            if Task.isCancelled { throw ScrollingScreenshotError.cancelled }
            DisplayPilotLog.screenshot.notice("Scrolling screenshot target activation failed")
            throw ScrollingScreenshotError.unsupportedView
        }
        guard await scrollDriver.hasScrollTarget(
            processIdentifier: targetApplication.processIdentifier
        ) else {
            if Task.isCancelled { throw ScrollingScreenshotError.cancelled }
            DisplayPilotLog.screenshot.notice("Scrolling screenshot action unavailable after target activation")
            throw ScrollingScreenshotError.unsupportedView
        }
        DisplayPilotLog.screenshot.info("Scrolling screenshot action resolved")

        let token = ScrollingScreenshotCancellationToken()
        cancellationToken = token
        progressController.show { token.cancel() }
        defer {
            progressController.hide()
            cancellationToken = nil
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("displaypilot-scrolling-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        var records: [ScrollingScreenshotFrameRecord] = []
        guard !token.isCancelled, !Task.isCancelled else { throw ScrollingScreenshotError.cancelled }
        var previous = try await screenCapture.capture(
            rect: selection.globalRect,
            displayID: selection.displayID
        )
        guard !token.isCancelled, !Task.isCancelled else { throw ScrollingScreenshotError.cancelled }
        try await store(previous, index: 0, overlap: 0, directory: directory, records: &records)
        var totalHeight = previous.height

        captureLoop: for index in 1..<Self.maximumFrames {
            guard !token.isCancelled, !Task.isCancelled else { throw ScrollingScreenshotError.cancelled }
            progressController.update(frame: index + 1, maximum: Self.maximumFrames)
            guard await ScrollingScreenshotTargetActivator.activate(targetApplication) else {
                if token.isCancelled || Task.isCancelled {
                    throw ScrollingScreenshotError.cancelled
                }
                throw ScrollingScreenshotError.unsupportedView
            }
            let scrollOutcome = await scrollDriver.scrollDown(
                processIdentifier: targetApplication.processIdentifier,
                isCancelled: { token.isCancelled }
            )
            switch scrollOutcome {
            case .advanced:
                break
            case .atEnd:
                if records.count == 1 { throw ScrollingScreenshotError.unsupportedView }
                break captureLoop
            case .cancelled:
                throw ScrollingScreenshotError.cancelled
            case .failed(let code):
                DisplayPilotLog.screenshot.notice(
                    "Scrolling screenshot action failed code=\(code, privacy: .public)"
                )
                throw ScrollingScreenshotError.unsupportedView
            }
            guard await token.wait(milliseconds: 480) else { throw ScrollingScreenshotError.cancelled }
            let current = try await screenCapture.capture(
                rect: selection.globalRect,
                displayID: selection.displayID
            )
            let comparison = await overlapDetector.compare(previous: previous, current: current)
            if comparison.isEffectivelyIdentical { break }
            guard let overlap = comparison.overlapPixels,
                  overlap >= 1,
                  overlap < current.height
            else { throw ScrollingScreenshotError.noOverlap }
            let addedHeight = current.height - overlap
            guard addedHeight >= 8 else { break }
            let newHeight = totalHeight + addedHeight
            guard current.width <= Self.maximumOutputPixels / max(newHeight, 1) else {
                throw ScrollingScreenshotError.outputTooLarge
            }
            try await store(current, index: index, overlap: overlap, directory: directory, records: &records)
            totalHeight = newHeight
            previous = current
        }

        guard records.count >= 2 else { throw ScrollingScreenshotError.unsupportedView }
        let result = try await compose(records: records, width: previous.width, totalHeight: totalHeight)
        guard !token.isCancelled, !Task.isCancelled else { throw ScrollingScreenshotError.cancelled }
        return result
    }

    func cancel() {
        cancellationToken?.cancel()
    }

    private func store(
        _ image: CGImage,
        index: Int,
        overlap: Int,
        directory: URL,
        records: inout [ScrollingScreenshotFrameRecord]
    ) async throws {
        let data = try await encoder.encode(image)
        let url = directory.appendingPathComponent(String(format: "%03d.png", index))
        do { try data.write(to: url, options: [.atomic]) }
        catch { throw ScrollingScreenshotError.storageFailed }
        records.append(.init(url: url, overlapPixels: overlap, height: image.height))
    }

    private func compose(
        records: [ScrollingScreenshotFrameRecord],
        width: Int,
        totalHeight: Int
    ) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) {
            guard width > 0,
                  totalHeight > 0,
                  width <= Self.maximumOutputPixels / totalHeight,
                  let context = CGContext(
                    data: nil,
                    width: width,
                    height: totalHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { throw ScrollingScreenshotError.compositionFailed }
            var top = totalHeight
            for (index, record) in records.enumerated() {
                guard let source = CGImageSourceCreateWithURL(record.url as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw ScrollingScreenshotError.compositionFailed
                }
                if index == 0 {
                    top -= image.height
                } else {
                    top -= image.height - record.overlapPixels
                }
                context.draw(image, in: CGRect(x: 0, y: top, width: width, height: image.height))
            }
            guard let result = context.makeImage() else { throw ScrollingScreenshotError.compositionFailed }
            return result
        }.value
    }

}

private struct ScrollingScreenshotFrameRecord: Sendable {
    var url: URL
    var overlapPixels: Int
    var height: Int
}
