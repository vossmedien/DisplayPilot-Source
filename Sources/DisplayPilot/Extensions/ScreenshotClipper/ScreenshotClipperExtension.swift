import CoreGraphics
import Foundation

actor ScreenshotClipperExtension: DisplayPilotExtension {
    nonisolated let descriptor: DisplayPilotExtensionDescriptor
    private let sessionController: any ScreenshotClipperSessionControlling
    private let encoder: ScreenshotPNGEncoder
    private var isStarted = false
    private var isExecuting = false
    private var generation: UInt64 = 0

    init(
        descriptor: DisplayPilotExtensionDescriptor,
        sessionController: any ScreenshotClipperSessionControlling,
        encoder: ScreenshotPNGEncoder = ScreenshotPNGEncoder()
    ) {
        self.descriptor = descriptor
        self.sessionController = sessionController
        self.encoder = encoder
    }

    func start(context: DisplayPilotExtensionContext) async throws {
        try context.require(.screenCapture)
        try context.require(.clipboardWrite)
        try context.require(.clipboardHistoryWrite)
        try context.require(.opticalCharacterRecognition)
        guard !isStarted else { return }
        generation &+= 1
        isStarted = true
    }

    func stop() async {
        generation &+= 1
        isStarted = false
        isExecuting = false
        await sessionController.cancel()
    }

    func execute(
        _ command: DisplayPilotExtensionCommand,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult {
        guard isStarted else { throw DisplayPilotExtensionError.inactive(descriptor.id) }
        guard !isExecuting else { throw DisplayPilotExtensionError.unavailable(descriptor.id) }
        guard command.commandID == .captureScreenshot else {
            throw DisplayPilotExtensionError.unsupportedCommand(command.commandID)
        }
        guard await context.overlayPresenter.requestPresentation(extensionID: descriptor.id) else {
            throw DisplayPilotExtensionError.unavailable(descriptor.id)
        }
        isExecuting = true
        let executionGeneration = generation
        defer {
            if generation == executionGeneration {
                isExecuting = false
                Task { await context.overlayPresenter.didDismiss(extensionID: descriptor.id) }
            }
        }

        DisplayPilotPerformanceTracer.event("Extension-Screenshot-Overlay")
        let request: ScreenshotClipperCaptureRequest = switch command.payload.string("captureRequest") {
        case ScreenshotShortcutOverrideAction.activeDisplay.rawValue:
            .activeDisplay
        case ScreenshotShortcutOverrideAction.region.rawValue:
            .mode(.region)
        default:
            .chooseMode
        }
        let session = try await sessionController.captureScreenshot(request: request)
        try requireCurrentExecution(executionGeneration)
        let isImageSourceAvailable: @MainActor () -> Bool = {
            DisplayPilotActionRuntime.shared.availability(for: .runExtension(
                extensionID: .screenshotClipper, commandID: .captureScreenshot
            )).isExecutable
        }
        var outcome = session.outcome
        while true {
            do {
                let result = try await deliver(
                    outcome, capture: session.capture, context: context,
                    generation: executionGeneration, isSourceAvailable: isImageSourceAvailable
                )
                await sessionController.finishDelivery()
                return result
            } catch {
                // The editor was closed for delivery, so it comes back with the
                // annotations until one destination has the image.
                try requireCurrentExecution(executionGeneration)
                let message = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                guard let next = try await sessionController.reopenEditor(errorMessage: message) else { throw error }
                try requireCurrentExecution(executionGeneration)
                outcome = next
            }
        }
    }

    private func deliver(
        _ outcome: ScreenshotEditorOutcome,
        capture: ScreenshotClipperCapture,
        context: DisplayPilotExtensionContext,
        generation executionGeneration: UInt64,
        isSourceAvailable isImageSourceAvailable: @escaping @MainActor () -> Bool
    ) async throws -> DisplayPilotExtensionCommandResult {
        if case .copyText(let text) = outcome {
            let result = try await context.clipboard.ingest(.text(.init(
                text: text, title: L10n.string("image.text.title", "Text im Bild"),
                classifications: [.text], sourceDisplayID: capture.sourceDisplayID
            )), policy: .copyAndStore(collectionIDs: [], isPinned: false))
            guard result.didCopy else { throw DisplayPilotExtensionError.unavailable(descriptor.id) }
            return .init(didComplete: true, output: ["copiedText": .bool(true)])
        }
        if case .pinned(let image) = outcome {
            try await ImageReferenceCoordinator.shared.present(
                image: image,
                title: L10n.string("extension.screenshotClipper.item.title", "Screenshot"),
                isSourceAvailable: isImageSourceAvailable,
                copyImage: { [weak self] image in
                    guard let self else { throw DisplayPilotExtensionError.cancelled }
                    try await self.copyReference(image, context: context, generation: executionGeneration)
                }
            )
            return DisplayPilotExtensionCommandResult(didComplete: true, output: ["pinned": .bool(true)])
        }
        if case .export(let image) = outcome {
            try await ProjectAssetPanelCoordinator.shared.presentImage(image, isSourceAvailable: isImageSourceAvailable)
            return .init(didComplete: true, output: ["exportOptionsOpened": .bool(true)])
        }
        guard case .copy(let finalImage) = outcome else {
            let saved: Bool
            let deleted: Bool
            switch outcome {
            case .saved: saved = true; deleted = false
            case .deleted: saved = false; deleted = true
            case .copy, .copyText, .pinned, .export: saved = false; deleted = false
            }
            return DisplayPilotExtensionCommandResult(didComplete: true, output: [
                "saved": .bool(saved),
                "deleted": .bool(deleted)
            ])
        }
        let pngData = try await encoder.encode(finalImage)
        try requireCurrentExecution(executionGeneration)
        let result = try await context.clipboard.ingest(
            .image(ExtensionImageArtifact(
                pngData: pngData,
                pixelWidth: finalImage.width,
                pixelHeight: finalImage.height,
                sourceDisplayID: capture.sourceDisplayID,
                title: L10n.string("extension.screenshotClipper.item.title", "Screenshot")
            )),
            policy: .copyAndStore(collectionIDs: [], isPinned: false)
        )
        guard result.didCopy else { throw DisplayPilotExtensionError.unavailable(descriptor.id) }
        return DisplayPilotExtensionCommandResult(didComplete: true, output: [
            "pixelWidth": .integer(Int64(finalImage.width)),
            "pixelHeight": .integer(Int64(finalImage.height)),
            "captureMode": .string(capture.mode.rawValue),
            "storedInHistory": .bool(result.storedItemID != nil)
        ])
    }

    private func copyReference(
        _ image: CGImage, context: DisplayPilotExtensionContext, generation: UInt64
    ) async throws {
        try requireCurrentExecution(generation)
        let data = try await encoder.encode(image)
        try requireCurrentExecution(generation)
        let result = try await context.clipboard.ingest(.image(.init(
            pngData: data, pixelWidth: image.width, pixelHeight: image.height,
            title: L10n.string("extension.screenshotClipper.item.title", "Screenshot")
        )), policy: .copyAndStore(collectionIDs: [], isPinned: false))
        guard result.didCopy else { throw DisplayPilotExtensionError.unavailable(descriptor.id) }
    }

    private func requireCurrentExecution(_ expected: UInt64) throws {
        try Task.checkCancellation()
        guard isStarted, generation == expected else { throw DisplayPilotExtensionError.cancelled }
    }
}
