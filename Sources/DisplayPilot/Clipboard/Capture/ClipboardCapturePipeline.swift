import Foundation

actor ClipboardCapturePipeline {
    typealias OutcomeHandler = @Sendable (ClipboardCaptureOutcome) async -> Void

    private let monitor: any ClipboardMonitoring
    private let writeCoordinator: ClipboardWriteCoordinator
    private let outcomeHandler: OutcomeHandler
    private var worker: Task<Void, Never>?

    init(
        monitor: any ClipboardMonitoring,
        processor: ClipboardCaptureProcessor,
        outcomeHandler: @escaping OutcomeHandler = { _ in }
    ) {
        self.monitor = monitor
        self.writeCoordinator = ClipboardWriteCoordinator(captureProcessor: processor)
        self.outcomeHandler = outcomeHandler
    }

    func start() async throws {
        guard worker == nil else { return }
        try Task.checkCancellation()
        try await writeCoordinator.prepare()
        try Task.checkCancellation()
        let events = monitor.events
        worker = Task { [writeCoordinator, outcomeHandler] in
            DisplayPilotLog.clipboard.info("Clipboard capture worker started")
            for await candidate in events {
                guard !Task.isCancelled else { return }
                let outcome: ClipboardCaptureOutcome
                do {
                    let result = try await writeCoordinator.perform(.externalPasteboardChange(candidate))
                    guard !Task.isCancelled else { return }
                    guard case .externalPasteboardChange(let captured) = result else {
                        outcome = .failed
                        guard !Task.isCancelled else { return }
                        await outcomeHandler(outcome)
                        continue
                    }
                    outcome = captured
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    outcome = .failed
                }
                guard !Task.isCancelled else { return }
                await outcomeHandler(outcome)
            }
            DisplayPilotLog.clipboard.notice("Clipboard capture worker event stream ended")
        }
        do {
            try await monitor.start()
            try Task.checkCancellation()
        } catch {
            let failedWorker = worker
            worker = nil
            failedWorker?.cancel()
            await monitor.stop()
            await failedWorker?.value
            throw error
        }
    }

    func update(settings: ClipboardSettings) async {
        await writeCoordinator.update(settings: settings)
    }

    func stop() async {
        let stoppedWorker = worker
        worker = nil
        stoppedWorker?.cancel()
        await monitor.stop()
        await stoppedWorker?.value
        await writeCoordinator.stop()
        DisplayPilotLog.clipboard.info("Clipboard capture worker stopped")
    }
}
