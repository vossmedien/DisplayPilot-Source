import Foundation
actor ScreenTextCaptureExtension: DisplayPilotExtension {
    nonisolated let descriptor: DisplayPilotExtensionDescriptor
    private let sessionController: any ScreenTextCaptureSessionControlling
    private var isStarted = false
    private var isExecuting = false
    private var defaultCollectionID: String?

    init(
        descriptor: DisplayPilotExtensionDescriptor,
        sessionController: any ScreenTextCaptureSessionControlling
    ) {
        self.descriptor = descriptor
        self.sessionController = sessionController
    }

    func start(context: DisplayPilotExtensionContext) async throws {
        try context.require(.screenCapture)
        try context.require(.opticalCharacterRecognition)
        try context.require(.clipboardWrite)
        try context.require(.clipboardHistoryWrite)
        isStarted = true
    }

    func stop() async {
        isStarted = false
        isExecuting = false
        defaultCollectionID = nil
        await sessionController.cancel()
    }

    func execute(
        _ command: DisplayPilotExtensionCommand,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult {
        guard isStarted else { throw DisplayPilotExtensionError.inactive(descriptor.id) }
        guard !isExecuting else { throw DisplayPilotExtensionError.unavailable(descriptor.id) }
        guard descriptor.commands.contains(where: { $0.id == command.commandID }) else {
            throw DisplayPilotExtensionError.unsupportedCommand(command.commandID)
        }
        guard await context.overlayPresenter.requestPresentation(extensionID: descriptor.id) else {
            throw DisplayPilotExtensionError.unavailable(descriptor.id)
        }
        DisplayPilotPerformanceTracer.event("Extension-OCR-Overlay")
        isExecuting = true
        defer {
            isExecuting = false
            Task { await context.overlayPresenter.didDismiss(extensionID: descriptor.id) }
        }

        let configuration = ScreenTextCaptureConfiguration(configuration: await context.configuration())
        let history = ScreenTextCaptureHistoryService(dataStore: context.dataStore)
        let capture: CapturedScreenText
        switch command.commandID {
        case .captureText, .captureTextQuick:
            let selection = try await sessionController.selectRegion()
            try await history.save(region: selection)
            capture = try await sessionController.recognizeText(
                selection: selection,
                configuration: command.commandID == .captureTextQuick
                    ? configuration.quickCopyRecognition
                    : configuration.recognition
            )
        case .capturePreviousTextRegion:
            guard let region = try await history.previousRegion() else {
                throw ScreenTextCaptureError.noPreviousRegion
            }
            capture = try await sessionController.recognizeText(
                selection: region.selection,
                configuration: configuration.recognition
            )
        case .captureCode:
            try context.require(.barcodeRecognition)
            let selection = try await sessionController.selectRegion()
            try await history.save(region: selection)
            capture = try await sessionController.recognizeCode(selection: selection)
        default:
            throw DisplayPilotExtensionError.unsupportedCommand(command.commandID)
        }
        if command.commandID == .captureTextQuick {
            return try await quickCopy(
                capture: capture,
                configuration: configuration,
                context: context
            )
        }
        return try await complete(
            capture: capture,
            configuration: configuration,
            context: context
        )
    }

    private func quickCopy(
        capture: CapturedScreenText,
        configuration: ScreenTextCaptureConfiguration,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult {
        let result = try await ingest(
            capture: capture,
            text: capture.text,
            policy: .copyOnly,
            context: context
        )
        if configuration.showsQuickCopyToast {
            await sessionController.showQuickCopyConfirmation(
                text: capture.text,
                characterCount: capture.text.count,
                isSensitive: result.output.bool("sensitive") ?? false
            )
        }
        return result
    }

    private func complete(
        capture initialCapture: CapturedScreenText,
        configuration: ScreenTextCaptureConfiguration,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult {
        var capture = initialCapture
        var combinedText = capture.text
        var selectedCollections = configuration.selectedCollectionIDs
        if selectedCollections.isEmpty, configuration.defaultAction != .copyOnly {
            if defaultCollectionID == nil {
                defaultCollectionID = try await context.clipboard.ensureDefaultCollection().id
            }
            selectedCollections = Set([defaultCollectionID].compactMap { $0 })
        }

        switch configuration.defaultAction {
        case .copyOnly:
            return try await ingest(
                capture: capture,
                text: combinedText,
                policy: .copyOnly,
                context: context
            )
        case .copyAndStore:
            return try await ingest(
                capture: capture,
                text: combinedText,
                policy: .copyAndStore(collectionIDs: selectedCollections, isPinned: false),
                context: context
            )
        case .review:
            break
        }

        while true {
            let collections = (try? await context.clipboard.availableCollections()) ?? []
            let action = await sessionController.review(
                capture: capture,
                text: combinedText,
                collections: collections,
                selectedCollectionIDs: selectedCollections
            )
            switch action {
            case .copyOnly(let text):
                return try await ingest(capture: capture, text: text, policy: .copyOnly, context: context)
            case .copyAndStore(let text, let collectionIDs):
                return try await ingest(
                    capture: capture,
                    text: text,
                    policy: .copyAndStore(collectionIDs: collectionIDs, isPinned: false),
                    context: context
                )
            case .saveSnippet(let text, let name, let collectionIDs):
                let artifact = textArtifact(capture: capture, text: text)
                let snippetID = try await context.clipboard.saveSnippet(
                    artifact,
                    name: name,
                    collectionIDs: collectionIDs
                )
                return DisplayPilotExtensionCommandResult(didComplete: true, output: [
                    "snippetID": .string(snippetID),
                    "characterCount": .integer(Int64(text.count))
                ])
            case .captureAnother(let text, let collectionIDs):
                selectedCollections = collectionIDs
                let selection = try await sessionController.selectRegion()
                try await ScreenTextCaptureHistoryService(dataStore: context.dataStore).save(region: selection)
                let next = try await sessionController.recognizeText(
                    selection: selection,
                    configuration: configuration.recognition
                )
                combinedText = [text, next.text]
                    .filter { !$0.isEmpty }
                    .joined(separator: configuration.additiveSeparator)
                capture = CapturedScreenText(
                    text: combinedText,
                    lineCount: capture.lineCount + next.lineCount,
                    selection: next.selection,
                    isCode: false,
                    symbology: nil
                )
            case .cancel:
                throw DisplayPilotExtensionError.cancelled
            }
        }
    }

    private func ingest(
        capture: CapturedScreenText,
        text: String,
        policy: ExtensionClipboardPolicy,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult {
        let result: ExtensionClipboardResult
        if capture.isCode, let symbology = capture.symbology {
            result = try await context.clipboard.ingest(
                .barcode(ExtensionBarcodeArtifact(
                    payload: text,
                    symbology: symbology,
                    sourceDisplayID: String(capture.selection.displayID)
                )),
                policy: policy
            )
        } else {
            result = try await context.clipboard.ingest(
                .text(textArtifact(capture: capture, text: text)),
                policy: policy
            )
        }
        return DisplayPilotExtensionCommandResult(didComplete: true, output: [
            "characterCount": .integer(Int64(text.count)),
            "storedInHistory": .bool(result.storedItemID != nil),
            "storedInProtectedVault": .bool(result.protectedVaultItemID != nil),
            "sensitive": .bool(result.wasSensitive),
            "isCode": .bool(capture.isCode)
        ])
    }

}
