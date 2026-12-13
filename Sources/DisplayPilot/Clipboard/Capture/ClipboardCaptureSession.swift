import Foundation

@MainActor
protocol ClipboardCaptureSessioning: AnyObject {
    func start() async throws
    func update(settings: ClipboardSettings) async
    func stop() async
}

@MainActor
final class NativeClipboardCaptureSession: ClipboardCaptureSessioning {
    private let pipeline: ClipboardCapturePipeline
    private let intentMonitor: ClipboardCopyIntentMonitor

    init(
        pipeline: ClipboardCapturePipeline,
        intentMonitor: ClipboardCopyIntentMonitor
    ) {
        self.pipeline = pipeline
        self.intentMonitor = intentMonitor
    }

    func start() async throws {
        try await pipeline.start()
        intentMonitor.start()
    }

    func update(settings: ClipboardSettings) async {
        await pipeline.update(settings: settings)
    }

    func stop() async {
        intentMonitor.stop()
        await pipeline.stop()
        ClipboardCutConfirmationFeedbackService.shared.cancel()
    }
}

@MainActor
enum NativeClipboardCaptureSessionFactory {
    static func make(
        settings: ClipboardSettings,
        device: LocalDeviceIdentity,
        repository: any ClipboardRepositoryAccess,
        contextResolver: any ClipboardCaptureContextResolving,
        sensitiveVault: any SensitiveClipboardVaultStoring,
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        outcomeHandler: @escaping ClipboardCapturePipeline.OutcomeHandler
    ) throws -> any ClipboardCaptureSessioning {
        let sourceResolver = WorkspaceClipboardSourceResolver(
            device: device,
            contextResolver: contextResolver
        )
        let ownBundleIdentifier = Bundle.main.bundleIdentifier
        let monitor = AdaptiveClipboardMonitor(
            reader: NativeClipboardPasteboardReader(),
            sourceResolver: sourceResolver,
            ownBundleIdentifier: ownBundleIdentifier,
            cutConfirmationHandler: { request in
                await MainActor.run {
                    ClipboardCutConfirmationFeedbackService.shared.confirm(request)
                }
            }
        )
        let processor = ClipboardCaptureProcessor(
            repository: repository,
            settings: settings,
            sensitiveVault: sensitiveVault,
            featureRuntimeAccessProvider: featureRuntimeAccessProvider
        )
        let pipeline = ClipboardCapturePipeline(
            monitor: monitor,
            processor: processor,
            outcomeHandler: outcomeHandler
        )
        let intentMonitor = ClipboardCopyIntentMonitor(sourceResolver: sourceResolver) { intent in
            await monitor.recordCopyIntent(intent)
        }
        return NativeClipboardCaptureSession(pipeline: pipeline, intentMonitor: intentMonitor)
    }
}
