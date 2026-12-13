import AppKit
import Foundation

@MainActor
protocol WindowIndexing: AnyObject {
    func indexWindows() -> [WindowSwitcherItem]
}

@MainActor
protocol WindowSwitcherFastIndexing: AnyObject {
    func fastIndexWindows() -> [WindowSwitcherItem]
}

@MainActor
protocol WindowSwitcherEnriching: AnyObject {
    func enrichWindows(from fastItems: [WindowSwitcherItem]) async -> [WindowSwitcherItem]
}

protocol WindowSwitcherFastIndexWorking: Sendable {
    func fastIndexWindowsOffMain() async -> [WindowSwitcherItem]
}

protocol WindowSwitcherCompleteIndexWorking: Sendable {
    func indexWindowsOffMain() async -> [WindowSwitcherItem]
}

protocol WindowSwitcherEnrichmentWorking: Sendable {
    func enrichWindowsOffMain(from fastItems: [WindowSwitcherItem]) async -> [WindowSwitcherItem]
}

@MainActor
protocol WindowFocusing: AnyObject {
    func focus(_ item: WindowSwitcherItem) throws
    func focusForSwitching(_ item: WindowSwitcherItem) throws
    func perform(_ action: WindowSwitcherAction, on item: WindowSwitcherItem) throws
    func perform(_ preset: WindowSnapPreset, on item: WindowSwitcherItem) throws
}

extension WindowFocusing {
    func focusForSwitching(_ item: WindowSwitcherItem) throws {
        try focus(item)
    }

    func perform(_ preset: WindowSnapPreset, on item: WindowSwitcherItem) throws {
        throw WindowSwitcherServiceError.actionUnavailable
    }
}

@MainActor
protocol WindowPreviewCapturing: AnyObject {
    func preview(for request: WindowSwitcherPreviewRequest, maxPixelSize: CGSize) async throws -> NSImage
    func previewBatches(
        for requests: [WindowSwitcherPreviewRequest],
        maxPixelSize: CGSize
    ) -> AsyncStream<WindowSwitcherPreviewBatch>
    func cancelPreviews()
}

struct WindowSwitcherPreviewBatch: @unchecked Sendable {
    var captured: [String: NSImage] = [:]
    var unavailable: [String: WindowSwitcherPreviewFallbackReason] = [:]
    private(set) var capturedItemIDs: [String] = []

    mutating func recordCaptured(_ image: NSImage, itemID: String) {
        if captured[itemID] == nil { capturedItemIDs.append(itemID) }
        captured[itemID] = image
    }
}

enum WindowSwitcherServiceError: LocalizedError {
    case accessibilityPermissionRequired
    case inputMonitoringPermissionRequired
    case screenRecordingPermissionRequired
    case missingWindowReference
    case windowIdentityChanged
    case captureUnsupported
    case actionUnavailable

    var errorDescription: String? {
        switch self {
        case .accessibilityPermissionRequired:
            L10n.string(
                "windowSwitcher.error.accessibilityRequired",
                "Bedienungshilfen-Zugriff ist erforderlich, um Fenster zu fokussieren, zu verschieben oder zu schließen."
            )
        case .inputMonitoringPermissionRequired:
            L10n.string(
                "windowSwitcher.error.inputMonitoringRequired",
                "Eingabeüberwachung ist erforderlich, damit DisplayPilot den Fensterwechsler-Shortcut global auswerten kann."
            )
        case .screenRecordingPermissionRequired:
            L10n.string(
                "windowSwitcher.error.screenRecordingRequired",
                "Bildschirmaufnahme ist für Live-Vorschauen erforderlich. Der Fensterwechsler kann ohne Vorschauen weiterlaufen."
            )
        case .missingWindowReference:
            L10n.string("windowSwitcher.error.missingWindow", "Das Fenster ist nicht mehr verfügbar.")
        case .windowIdentityChanged:
            L10n.string("windowSwitcher.error.identityChanged", "Das Fenster hat sich geändert und wird neu zugeordnet.")
        case .captureUnsupported:
            L10n.string("windowSwitcher.error.captureUnsupported", "Dieses Fenster unterstützt keine Live-Vorschau.")
        case .actionUnavailable:
            L10n.string("windowSwitcher.error.actionUnavailable", "Diese Aktion ist für das Fenster nicht verfügbar.")
        }
    }
}

extension WindowPreviewCapturing {
    func cancelPreviews() {
        WindowSwitcherPreviewProducerRegistry.shared.cancelAll(owner: self)
    }

    func previewBatches(
        for requests: [WindowSwitcherPreviewRequest],
        maxPixelSize: CGSize
    ) -> AsyncStream<WindowSwitcherPreviewBatch> {
        AsyncStream { continuation in
            let token = UUID()
            let producer = Task { @MainActor in
                defer {
                    WindowSwitcherPreviewProducerRegistry.shared.finish(
                        owner: self,
                        token: token
                    )
                }
                var batch = WindowSwitcherPreviewBatch()
                var lastFlush = ContinuousClock.now

                for request in requests {
                    if Task.isCancelled {
                        continuation.finish()
                        return
                    }

                    do {
                        let image = try await preview(
                            for: request,
                            maxPixelSize: request.capturePixelSize(maxPixelSize: maxPixelSize)
                        )
                        batch.recordCaptured(image, itemID: request.itemID)
                    } catch {
                        guard !Task.isCancelled else {
                            continuation.finish()
                            return
                        }
                        batch.unavailable[request.itemID] = Self.fallbackReason(for: error)
                    }

                    let elapsed = lastFlush.duration(to: .now)
                    if batch.captured.count + batch.unavailable.count >= 4 ||
                        elapsed >= .milliseconds(80) {
                        continuation.yield(batch)
                        batch = WindowSwitcherPreviewBatch()
                        lastFlush = .now
                    }
                }

                if !batch.captured.isEmpty || !batch.unavailable.isEmpty {
                    continuation.yield(batch)
                }
                continuation.finish()
            }
            WindowSwitcherPreviewProducerRegistry.shared.registerMainActorTask(
                producer,
                owner: self,
                token: token
            )
            continuation.onTermination = { @Sendable _ in producer.cancel() }
        }
    }

    private static func fallbackReason(for error: Error) -> WindowSwitcherPreviewFallbackReason {
        switch error as? WindowSwitcherServiceError {
        case .screenRecordingPermissionRequired:
            .permissionMissing
        case .missingWindowReference:
            .windowReferenceMissing
        case .windowIdentityChanged:
            .identityChanged
        case .captureUnsupported:
            .captureUnsupported
        default:
            .captureFailedRetryable
        }
    }
}
