import AppKit
import Foundation
import OSLog
import ScreenCaptureKit
final class WindowSwitcherPreviewCaptureService: WindowPreviewCapturing, @unchecked Sendable {
    nonisolated private static let logger = Logger(
        subsystem: "de.vossmedien.DisplayPilot",
        category: "WindowSwitcherPreviewCapture"
    )
    private let permissionChecker: PermissionChecking

    init(permissionChecker: PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
    }

    nonisolated func preview(for request: WindowSwitcherPreviewRequest, maxPixelSize: CGSize) async throws -> NSImage {
        try Task.checkCancellation()
        guard permissionChecker.isScreenRecordingTrusted(prompt: false) else {
            throw WindowSwitcherServiceError.screenRecordingPermissionRequired
        }

        if let preview = WindowSwitcherWindowServerPreviewCapture.preview(
            for: request,
            maxPixelSize: maxPixelSize
        ) {
            return preview
        }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let resolution = WindowSwitcherPreviewWindowResolver.resolveWindow(
            for: request,
            in: content.windows
        )
        guard case .matched(let window) = resolution else {
            throw Self.serviceError(for: resolution)
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = WindowSwitcherPreviewCaptureConfiguration.make(
            maxPixelSize: maxPixelSize,
            sourceFrame: window.frame
        )

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        try Task.checkCancellation()
        guard WindowSwitcherPreviewWindowResolver.requestStillMatchesRunningProcess(request) else {
            throw WindowSwitcherServiceError.windowIdentityChanged
        }
        return Self.previewImage(from: image)
    }

    nonisolated func previewBatches(
        for requests: [WindowSwitcherPreviewRequest],
        maxPixelSize: CGSize
    ) -> AsyncStream<WindowSwitcherPreviewBatch> {
        AsyncStream { continuation in
            let captureTask = WindowSwitcherPreviewProducerRegistry.shared.startDetached(
                owner: self
            ) {
                guard self.permissionChecker.isScreenRecordingTrusted(prompt: false) else {
                    var batch = WindowSwitcherPreviewBatch()
                    for request in requests {
                        batch.unavailable[request.itemID] = .permissionMissing
                    }
                    continuation.yield(batch)
                    continuation.finish()
                    return
                }

                do {
                    var batch = WindowSwitcherPreviewBatch()
                    var lastFlush = ContinuousClock.now
                    var unresolvedRequests: [WindowSwitcherPreviewRequest] = []

                    for request in requests {
                        guard !Task.isCancelled else {
                            continuation.finish()
                            return
                        }
                        if let preview = WindowSwitcherWindowServerPreviewCapture.preview(
                            for: request,
                            maxPixelSize: request.capturePixelSize(maxPixelSize: maxPixelSize)
                        ) {
                            batch.recordCaptured(preview, itemID: request.itemID)
                            Self.flushIfNeeded(
                                &batch,
                                lastFlush: &lastFlush,
                                continuation: continuation,
                                force: false
                            )
                        } else {
                            unresolvedRequests.append(request)
                        }
                    }

                    guard !unresolvedRequests.isEmpty else {
                        Self.flushIfNeeded(
                            &batch,
                            lastFlush: &lastFlush,
                            continuation: continuation,
                            force: true
                        )
                        continuation.finish()
                        return
                    }

                    let content = try await SCShareableContent.excludingDesktopWindows(
                        false,
                        onScreenWindowsOnly: false
                    )
                    var candidates: [PreviewCaptureCandidate] = []

                    for request in unresolvedRequests {
                        if Task.isCancelled {
                            continuation.finish()
                            return
                        }

                        let resolution = WindowSwitcherPreviewWindowResolver.resolveWindow(
                            for: request,
                            in: content.windows
                        )
                        guard case .matched(let window) = resolution else {
                            batch.unavailable[request.itemID] = request.isMinimized
                                ? .minimized
                                : Self.fallbackReason(for: resolution)
                            Self.flushIfNeeded(&batch, lastFlush: &lastFlush, continuation: continuation, force: false)
                            continue
                        }
                        candidates.append(PreviewCaptureCandidate(request: request, window: window))
                    }

                    if let selectedCandidate = candidates.first {
                        let result = await Self.capture(selectedCandidate, maxPixelSize: maxPixelSize)
                        Self.append(result, to: &batch)
                        Self.flushIfNeeded(&batch, lastFlush: &lastFlush, continuation: continuation, force: false)
                    }

                    let remainingCandidates = candidates.dropFirst()
                    await withTaskGroup(of: IndexedPreviewCaptureResult.self) { group in
                        var iterator = remainingCandidates.enumerated().makeIterator()
                        for _ in 0..<2 {
                            guard let (index, candidate) = iterator.next() else { break }
                            group.addTask(priority: .utility) {
                                IndexedPreviewCaptureResult(
                                    index: index,
                                    result: await Self.capture(candidate, maxPixelSize: maxPixelSize)
                                )
                            }
                        }

                        var pending: [Int: PreviewCaptureResult] = [:]
                        var nextIndex = 0
                        while let indexedResult = await group.next() {
                            pending[indexedResult.index] = indexedResult.result
                            while let result = pending.removeValue(forKey: nextIndex) {
                                Self.append(result, to: &batch)
                                Self.flushIfNeeded(
                                    &batch,
                                    lastFlush: &lastFlush,
                                    continuation: continuation,
                                    force: false
                                )
                                nextIndex += 1
                            }

                            if let (index, candidate) = iterator.next() {
                                group.addTask(priority: .utility) {
                                    IndexedPreviewCaptureResult(
                                        index: index,
                                        result: await Self.capture(candidate, maxPixelSize: maxPixelSize)
                                    )
                                }
                            }
                        }
                    }

                    Self.flushIfNeeded(&batch, lastFlush: &lastFlush, continuation: continuation, force: true)
                    continuation.finish()
                } catch {
                    var batch = WindowSwitcherPreviewBatch()
                    for request in requests {
                        batch.unavailable[request.itemID] = Self.fallbackReason(for: error)
                    }
                    continuation.yield(batch)
                    continuation.finish()
                }
            }
            continuation.onTermination = { @Sendable _ in
                captureTask.cancel()
            }
        }
    }

    nonisolated private static func capture(
        _ candidate: PreviewCaptureCandidate,
        maxPixelSize: CGSize
    ) async -> PreviewCaptureResult {
        do {
            try Task.checkCancellation()
            let filter = SCContentFilter(desktopIndependentWindow: candidate.window)
            let configuration = WindowSwitcherPreviewCaptureConfiguration.make(
                maxPixelSize: maxPixelSize,
                sourceFrame: candidate.window.frame
            )
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
            try Task.checkCancellation()
            guard WindowSwitcherPreviewWindowResolver.requestStillMatchesRunningProcess(
                candidate.request
            ) else {
                throw WindowSwitcherServiceError.windowIdentityChanged
            }
            return PreviewCaptureResult(
                itemID: candidate.request.itemID,
                image: previewImage(from: image),
                fallbackReason: nil
            )
        } catch {
            let failure = error as NSError
            logger.error(
                "Preview capture failed domain=\(failure.domain, privacy: .public) code=\(failure.code, privacy: .public)"
            )
            return PreviewCaptureResult(
                itemID: candidate.request.itemID,
                image: nil,
                fallbackReason: fallbackReason(for: error)
            )
        }
    }

}
