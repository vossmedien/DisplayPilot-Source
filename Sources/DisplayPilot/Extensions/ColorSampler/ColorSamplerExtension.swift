import Foundation

actor ColorSamplerExtension: DisplayPilotExtension {
    nonisolated let descriptor: DisplayPilotExtensionDescriptor
    private let sessionController: any ColorSamplerSessionControlling
    private let conversionService: ColorConversionService
    private var isStarted = false
    private var defaultCollectionID: String?

    init(
        descriptor: DisplayPilotExtensionDescriptor,
        sessionController: any ColorSamplerSessionControlling,
        conversionService: ColorConversionService = ColorConversionService()
    ) {
        self.descriptor = descriptor
        self.sessionController = sessionController
        self.conversionService = conversionService
    }

    func start(context: DisplayPilotExtensionContext) async throws {
        try context.require(.colorSampling)
        try context.require(.screenCapture)
        try context.require(.clipboardWrite)
        try context.require(.clipboardHistoryWrite)
        isStarted = true
    }

    func stop() async {
        isStarted = false
        defaultCollectionID = nil
        await sessionController.cancel()
    }

    func execute(
        _ command: DisplayPilotExtensionCommand,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult {
        guard isStarted else { throw DisplayPilotExtensionError.inactive(descriptor.id) }
        guard command.commandID == .pickColor else {
            throw DisplayPilotExtensionError.unsupportedCommand(command.commandID)
        }
        let configuration = ColorSamplerConfiguration(configuration: await context.configuration())
        guard await context.overlayPresenter.requestPresentation(extensionID: descriptor.id) else {
            throw DisplayPilotExtensionError.unavailable(descriptor.id)
        }
        DisplayPilotPerformanceTracer.event("Extension-Color-Overlay")
        do {
            let sample = try await sessionController.pickColor(configuration: configuration)
            let formatted = conversionService.format(
                sample.color,
                as: configuration.outputFormat,
                options: configuration.formatting
            )
            let artifact = DisplayPilotExtensionArtifact.color(ExtensionColorArtifact(
                formattedValue: formatted,
                red: sample.color.red,
                green: sample.color.green,
                blue: sample.color.blue,
                alpha: sample.color.alpha,
                colorSpaceName: sample.color.sourceColorSpace,
                sourceDisplayID: String(sample.displayID)
            ))
            let collectionIDs: Set<String>
            if configuration.storesInClipboardHistory {
                if defaultCollectionID == nil {
                    defaultCollectionID = try await context.clipboard.ensureDefaultCollection().id
                }
                collectionIDs = Set([defaultCollectionID].compactMap { $0 })
            } else {
                collectionIDs = []
            }
            let clipboardResult = try await context.clipboard.ingest(
                artifact,
                policy: configuration.storesInClipboardHistory
                    ? .copyAndStore(collectionIDs: collectionIDs, isPinned: false)
                    : .copyOnly
            )
            do {
                _ = try await ColorLibraryService(dataStore: context.dataStore).record(
                    value: sample.color,
                    formattedValue: formatted,
                    maximumCount: configuration.maximumRecentColors
                )
            } catch {
                DisplayPilotLog.app.error("Color sampler recent-color persistence failed without color data")
            }
            await context.overlayPresenter.didDismiss(extensionID: descriptor.id)
            return DisplayPilotExtensionCommandResult(didComplete: true, output: [
                "value": .string(formatted),
                "format": .string(configuration.outputFormat.rawValue),
                "red": .number(sample.color.red),
                "green": .number(sample.color.green),
                "blue": .number(sample.color.blue),
                "alpha": .number(sample.color.alpha),
                "storedInHistory": .bool(clipboardResult.storedItemID != nil)
            ])
        } catch {
            await context.overlayPresenter.didDismiss(extensionID: descriptor.id)
            throw error
        }
    }
}
