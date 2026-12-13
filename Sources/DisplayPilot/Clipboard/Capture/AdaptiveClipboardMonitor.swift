import Foundation
actor AdaptiveClipboardMonitor: ClipboardMonitoring, ClipboardCopyIntentRecording {
    nonisolated let events: AsyncStream<ClipboardCaptureCandidate>

    private let reader: any ClipboardPasteboardReading
    private let sourceResolver: any ClipboardSourceResolving
    private let configuration: ClipboardMonitorConfiguration
    private let ownBundleIdentifier: String?
    private let cutConfirmationHandler: @Sendable (ClipboardCutConfirmationRequest) async -> Void
    private let continuation: AsyncStream<ClipboardCaptureCandidate>.Continuation
    private var pollTask: Task<Void, Never>?
    private var intentPollTask: Task<Void, Never>?
    private var cutConfirmationTask: Task<Void, Never>?
    private var lastSeenChangeCount: Int?
    private var latestIntent: ClipboardCopyIntent?
    private var recentChange: RecentPasteboardChange?
    private var remainingActivePolls = 0
    private var observedChangeCount = 0
    private var unrecoverableIntermediateChangeCount = 0

    init(
        reader: any ClipboardPasteboardReading,
        sourceResolver: any ClipboardSourceResolving,
        configuration: ClipboardMonitorConfiguration = ClipboardMonitorConfiguration(),
        ownBundleIdentifier: String? = Bundle.main.bundleIdentifier,
        cutConfirmationHandler: @escaping @Sendable (
            ClipboardCutConfirmationRequest
        ) async -> Void = { _ in }
    ) {
        let stream = AsyncStream<ClipboardCaptureCandidate>.makeStream(
            bufferingPolicy: .bufferingNewest(8)
        )
        events = stream.stream
        continuation = stream.continuation
        self.reader = reader
        self.sourceResolver = sourceResolver
        self.configuration = configuration
        self.ownBundleIdentifier = ownBundleIdentifier
        self.cutConfirmationHandler = cutConfirmationHandler
    }

    func start() async {
        guard pollTask == nil else { return }
        lastSeenChangeCount = await reader.changeCount()
        pollTask = Task { [weak self] in
            await self?.runPollLoop()
        }
    }

    func stop() {
        pollTask?.cancel()
        intentPollTask?.cancel()
        cutConfirmationTask?.cancel()
        pollTask = nil
        intentPollTask = nil
        cutConfirmationTask = nil
        latestIntent = nil
        recentChange = nil
        lastSeenChangeCount = nil
        remainingActivePolls = 0
    }

    func diagnostics() -> ClipboardMonitorDiagnostics {
        ClipboardMonitorDiagnostics(
            latestChangeCount: lastSeenChangeCount,
            observedChangeCount: observedChangeCount,
            unrecoverableIntermediateChangeCount: unrecoverableIntermediateChangeCount
        )
    }

    func recordCopyIntent(_ intent: ClipboardCopyIntent) async {
        guard pollTask != nil, !Task.isCancelled else { return }
        latestIntent = intent
        intentPollTask?.cancel()
        intentPollTask = Task { [weak self] in
            await self?.runIntentPolls()
        }

        // Source/context resolution can finish after the pasteboard poll. In
        // that case, confirm only the still-current, single observed change.
        guard let recentChange,
              recentChange.matches(intent, correlationSeconds: configuration.copyIntentCorrelationSeconds)
        else { return }
        let currentChangeCount = await reader.changeCount()
        guard !Task.isCancelled, pollTask != nil,
              latestIntent == intent,
              self.recentChange == recentChange,
              lastSeenChangeCount == recentChange.changeCount,
              currentChangeCount == recentChange.changeCount
        else { return }
        scheduleCutConfirmation(change: recentChange, intent: intent)
        latestIntent = nil
        self.recentChange = nil
    }

    private func runPollLoop() async {
        while !Task.isCancelled {
            let usesActiveInterval = remainingActivePolls > 0
            if usesActiveInterval { remainingActivePolls -= 1 }
            try? await Task.sleep(nanoseconds: usesActiveInterval
                ? configuration.activePollNanoseconds
                : configuration.idlePollNanoseconds)
            guard !Task.isCancelled else { return }
            await pollIfChanged()
        }
    }

    private func runIntentPolls() async {
        let delays: [UInt64] = [0, 20_000_000, 35_000_000, 70_000_000, 140_000_000, 280_000_000]
        for delay in delays {
            guard !Task.isCancelled else { return }
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            guard !Task.isCancelled else { return }
            await pollIfChanged()
        }
    }

    private func pollIfChanged() async {
        let currentChangeCount = await reader.changeCount()
        guard currentChangeCount != lastSeenChangeCount else { return }
        let previousChangeCount = lastSeenChangeCount
        if let previous = previousChangeCount, currentChangeCount > previous {
            let delta = currentChangeCount - previous
            observedChangeCount += 1
            if delta > 1 {
                unrecoverableIntermediateChangeCount += delta - 1
                DisplayPilotLog.clipboard.notice(
                    "Clipboard changeCount advanced by \(delta, privacy: .public); macOS exposes only the latest state"
                )
            }
        }
        remainingActivePolls = configuration.activePollCount

        do {
            let snapshot = try await reader.snapshot()
            lastSeenChangeCount = snapshot.changeCount
            let timing = correlatedIntent(for: snapshot.observedAt)
            let source = await resolvedSource(snapshot: snapshot, correlatedIntent: timing)
            let candidate = ClipboardCaptureCandidate(
                representations: snapshot.representations,
                source: source,
                occurredAt: timing?.occurredAt ?? snapshot.observedAt,
                observedAt: snapshot.observedAt,
                pasteboardTypes: snapshot.pasteboardTypes,
                selfWriteToken: snapshot.selfWriteToken
            )
            publish(candidate)
            let change = RecentPasteboardChange(
                snapshot: snapshot,
                source: source,
                previousChangeCount: previousChangeCount
            )
            recentChange = change
            if let timing, change.matches(timing, correlationSeconds: configuration.copyIntentCorrelationSeconds) {
                scheduleCutConfirmation(change: change, intent: timing)
                recentChange = nil
            }
        } catch {
            lastSeenChangeCount = currentChangeCount
            recentChange = nil
            DisplayPilotLog.clipboard.error("Clipboard snapshot failed without content disclosure")
        }
    }

    private func scheduleCutConfirmation(
        change: RecentPasteboardChange,
        intent: ClipboardCopyIntent
    ) {
        guard let processIdentifier = intent.targetProcessIdentifier,
              let intendedBundleIdentifier = intent.source.bundleIdentifier
        else { return }

        let request = ClipboardCutConfirmationRequest(
            kind: .clipboard,
            processIdentifier: processIdentifier,
            sourceBundleIdentifier: intendedBundleIdentifier,
            sourceDisplayIdentifier: intent.source.displayIdentifier,
            pasteboardTypes: change.pasteboardTypes,
            occurredAt: intent.occurredAt
        )
        cutConfirmationTask?.cancel()
        cutConfirmationTask = Task { [cutConfirmationHandler] in
            guard !Task.isCancelled else { return }
            await cutConfirmationHandler(request)
        }
    }

    private func correlatedIntent(for observedAt: Date) -> ClipboardCopyIntent? {
        guard let latestIntent else { return nil }
        let interval = observedAt.timeIntervalSince(latestIntent.occurredAt)
        guard interval >= -0.05, interval <= configuration.copyIntentCorrelationSeconds else {
            if interval > configuration.copyIntentCorrelationSeconds { self.latestIntent = nil }
            return nil
        }
        self.latestIntent = nil
        return latestIntent
    }

    private func resolvedSource(
        snapshot: ClipboardPasteboardSnapshot,
        correlatedIntent: ClipboardCopyIntent?
    ) async -> ClipboardSource {
        if let bundleIdentifier = snapshot.declaredSourceBundleIdentifier {
            return await sourceResolver.source(bundleIdentifier: bundleIdentifier, confidence: .declared)
        }
        if var source = correlatedIntent?.source {
            source.confidence = .inferred
            return source
        }
        var source = await sourceResolver.currentSource(confidence: .observed)
        guard let ownBundleIdentifier,
              snapshot.selfWriteToken == nil,
              source.bundleIdentifier == ownBundleIdentifier
        else { return source }
        source.bundleIdentifier = nil
        source.applicationName = nil
        source.displayIdentifier = nil
        source.displayName = nil
        source.workspaceIdentifier = nil
        source.workspaceName = nil
        source.projectIdentifier = nil
        source.projectName = nil
        source.webURL = nil
        source.confidence = .unknown
        return source
    }

    private func publish(_ candidate: ClipboardCaptureCandidate) {
        switch continuation.yield(candidate) {
        case .enqueued:
            break
        case .dropped:
            DisplayPilotLog.clipboard.notice("Clipboard capture queue dropped an event")
        case .terminated:
            DisplayPilotLog.clipboard.notice("Clipboard capture event stream is terminated")
        @unknown default:
            break
        }
    }
}
