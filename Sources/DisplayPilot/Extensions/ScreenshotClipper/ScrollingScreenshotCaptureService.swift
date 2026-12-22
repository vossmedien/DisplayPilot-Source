import AppKit
import CoreGraphics
import Foundation
import ImageIO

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
        // The first frame is stored once the second one shows what stays fixed.
        var bands: ScrollingScreenshotStickyBands?
        var totalHeight = 0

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
                if records.isEmpty { throw ScrollingScreenshotError.unsupportedView }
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
            if await overlapDetector.compare(previous: previous, current: current).isEffectivelyIdentical { break }
            let fixed: ScrollingScreenshotStickyBands
            if let bands {
                fixed = bands
            } else {
                fixed = await ScrollingScreenshotStickyBands.detect(previous: previous, current: current)
            }
            guard previous.width == current.width, previous.height == current.height,
                  let previousContent = fixed.content(of: previous),
                  let currentContent = fixed.content(of: current)
            else { throw ScrollingScreenshotError.noOverlap }
            let comparison = await overlapDetector.compare(previous: previousContent, current: currentContent)
            if comparison.isEffectivelyIdentical { break }
            guard let overlap = comparison.overlapPixels,
                  overlap >= 1,
                  overlap < currentContent.height
            else { throw ScrollingScreenshotError.noOverlap }
            let addedHeight = currentContent.height - overlap
            guard addedHeight >= 8 else { break }
            if bands == nil {
                guard let head = fixed.leadingPart(of: previous) else { throw ScrollingScreenshotError.compositionFailed }
                try await store(head, index: 0, overlap: 0, directory: directory, records: &records)
                totalHeight = head.height
                bands = fixed
            }
            let newHeight = totalHeight + addedHeight
            guard current.width <= Self.maximumOutputPixels / max(newHeight + fixed.bottom, 1) else {
                throw ScrollingScreenshotError.outputTooLarge
            }
            try await store(currentContent, index: index, overlap: overlap, directory: directory, records: &records)
            totalHeight = newHeight
            previous = current
        }

        guard records.count >= 2, let bands else { throw ScrollingScreenshotError.unsupportedView }
        if let footer = bands.footer(of: previous) {
            try await store(footer, index: Self.maximumFrames, overlap: 0, directory: directory, records: &records)
            totalHeight += footer.height
        }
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
