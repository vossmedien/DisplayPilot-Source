@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit
import AppKit
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore
import VideoToolbox

struct RecorderLiveSessionResult: Equatable, Sendable {
    var projectID: UUID
    var bundleURL: URL
}

enum RecorderLiveSessionCancellationOutcome: Equatable, Sendable {
    case discarded
    case alreadyFinished
    case recoveryPreserved(code: String)
}

enum RecorderLiveSessionError: LocalizedError {
    case invalidState
    case microphonePermissionDenied
    case cameraPermissionDenied
    case captureStopped
    case projectCouldNotBeFinalized

    var errorDescription: String? {
        switch self {
        case .invalidState:
            L10n.string("recorder.error.invalidState", "Die Aufnahme befindet sich in einem ungültigen Zustand.")
        case .microphonePermissionDenied:
            L10n.string("recorder.error.microphonePermission", "Der Mikrofonzugriff wurde nicht erlaubt.")
        case .cameraPermissionDenied:
            L10n.string("recorder.error.cameraPermission", "Der Kamerazugriff wurde nicht erlaubt.")
        case .captureStopped:
            L10n.string("recorder.error.captureStopped", "Die Aufnahmequelle ist nicht mehr verfügbar.")
        case .projectCouldNotBeFinalized:
            L10n.string("recorder.error.finalize", "Das aufgenommene Projekt konnte nicht finalisiert werden.")
        }
    }
}

actor RecorderLiveSession {
    enum State: Equatable {
        case prepared
        case recording
        case paused
        case stopped
        case interrupted
        case cancelled
    }

    let source: RecorderSourceSelectionSummary
    let contentFilter: SCContentFilter
    let configuration: CaptureConfiguration
    let validatedConfiguration: ValidatedCaptureConfiguration
    let projectID: UUID
    let bundleURL: URL
    let projectStore: RecorderProjectStore
    let recovery: CaptureRecoveryCoordinator
    let presentationPreset: RecorderPresentationPreset
    let storageGuard = CaptureStorageGuard()
    let timeline = CaptureTimelineMapper()
    let fileManager = FileManager()
    let screenQueue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.recorder.screen",
        qos: .userInteractive
    )
    let audioQueue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.recorder.audio",
        qos: .userInitiated
    )

    var state: State = .prepared
    var receiver: RecorderStreamOutput?
    var stream: SCStream?
    var cameraCapture: RecorderCameraCapture?
    var cursorMonitor: RecorderCursorEventMonitor?
    var cursorWriter: RecorderCursorEventWriter?
    var writer: RecorderSegmentMediaWriter?
    var activeWorkspace: CaptureSegmentWorkspace?
    var nextSegmentIndex = 0
    var latestProjectMilliseconds: Int64 = 0
    var finalizedBytes: Int64 = 0
    var writerDroppedScreenFrames: Int64 = 0
    var writerDroppedNonScreenSamples: Int64 = 0
    var finalizedReceiverMetrics = RecorderStreamOutputMetrics()
    var interruptionReason: String?
    var interruptionTask: Task<String, Never>?
    var latestAvailableBytes: Int64 = 0
    var segmentRotationTask: Task<Void, Never>?
    var segmentFinalizationTask: Task<Void, Error>?
    var segmentEndTime: CMTime?
    var retiringSegment: RecorderRetiringSegment?
    var retirementTask: Task<Void, Error>?
    var sampleGateIsActive = false
    var sampleGateWaiters: [CheckedContinuation<Void, Never>] = []
    let displaySleepAssertion = RecorderDisplaySleepAssertion()
    var microphoneMonitor: RecorderMicrophoneMonitor?
    var microphoneDisconnected = false
    var lifecycleOperationIsActive = false
    var lifecycleOperationWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        source: RecorderSourceSelectionSummary,
        contentFilter: SCContentFilter,
        configuration: CaptureConfiguration,
        validatedConfiguration: ValidatedCaptureConfiguration,
        projectID: UUID,
        bundleURL: URL,
        projectStore: RecorderProjectStore,
        recovery: CaptureRecoveryCoordinator,
        presentationPreset: RecorderPresentationPreset
    ) {
        self.source = source
        self.contentFilter = contentFilter
        self.configuration = configuration
        self.validatedConfiguration = validatedConfiguration
        self.projectID = projectID
        self.bundleURL = bundleURL
        self.projectStore = projectStore
        self.recovery = recovery
        self.presentationPreset = presentationPreset.normalized()
    }

    static func make(
        source: RecorderSourceSelectionSummary,
        contentFilter: SCContentFilter,
        configuration: CaptureConfiguration,
        presentationPreset: RecorderPresentationPreset = .originals,
        projectLibrary: RecorderProjectLibrary = RecorderProjectLibrary()
    ) async throws -> RecorderLiveSession {
        if configuration.microphone != nil,
           !mediaPermissionIsAuthorized(for: .audio) {
            throw RecorderLiveSessionError.microphonePermissionDenied
        }
        if configuration.camera != nil,
           !mediaPermissionIsAuthorized(for: .video) {
            throw RecorderLiveSessionError.cameraPermissionDenied
        }

        let capabilities = try currentCapabilities(
            source: source,
            filter: contentFilter
        )
        let validated = try CaptureConfigurationValidator.validate(
            configuration,
            against: capabilities
        )
        let projectID = UUID()
        let bundleURL = try projectLibrary.newBundleURL(projectID: projectID)
        let store = projectLibrary.projectStore
        let now = Date()
        let document = RecorderProjectDocument(
            manifest: RecorderProjectManifest(
                projectID: projectID,
                createdAt: now,
                modifiedAt: now,
                appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev",
                appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "dev",
                sourceCommit: Bundle.main.object(forInfoDictionaryKey: "DisplayPilotSourceCommit") as? String ?? "development",
                source: sourceDescriptor(
                    selection: source,
                    dimensions: validated.encoding.dimensions,
                    frameRate: configuration.frameRate.rawValue
                )
            ),
            recovery: RecorderRecoveryState(
                isIncompleteCapture: true,
                lastCheckpointAt: now
            )
        )
        try await store.save(document, to: bundleURL)
        let recovery = CaptureRecoveryCoordinator(
            rootURL: bundleURL.appendingPathComponent("media", isDirectory: true)
        )
        try await recovery.prepare(
            captureID: projectID,
            configuration: configuration,
            now: now
        )

        let session = RecorderLiveSession(
            source: source,
            contentFilter: contentFilter,
            configuration: configuration,
            validatedConfiguration: validated,
            projectID: projectID,
            bundleURL: bundleURL,
            projectStore: store,
            recovery: recovery,
            presentationPreset: presentationPreset
        )
        do {
            try await session.configureOutputs()
            return session
        } catch {
            // Device discovery and output construction are separated by
            // asynchronous UI work. If an optional device disappears in that
            // interval, do not leave an empty recovery project behind.
            await session.cancel()
            throw error
        }
    }

    func start() async throws {
        await acquireLifecycleOperation()
        defer { releaseLifecycleOperation() }
        if state == .recording { return }
        guard state == .prepared else { throw RecorderLiveSessionError.invalidState }
        do {
            try await beginPendingSegment(timelineSegmentID: UUID())
            guard state == .prepared else { throw RecorderLiveSessionError.invalidState }
            state = .recording
            try await startCaptureSources()
            guard state == .recording else { throw RecorderLiveSessionError.invalidState }
            scheduleSegmentRotation()
        } catch {
            if state == .cancelled {
                await discardCancelledArtifacts()
            } else if !(await hasRecoverableScreenMedia()) {
                // A failed source start before the first screen frame contains
                // nothing the editor can recover. Remove the empty bundle;
                // once screen media exists, the normal interruption path
                // preserves it instead.
                await cancel()
            } else if state != .interrupted {
                await interrupt(failureCode: "capture-start-failure")
            }
            throw error
        }
    }

    func pause() async throws {
        await acquireLifecycleOperation()
        defer { releaseLifecycleOperation() }
        if state == .paused { return }
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        await quiesceSegmentRotation()
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        let requestedAt = CMClockGetTime(CMClockGetHostTimeClock())
        try await stopCaptureSources()
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        let boundary = try await segmentBoundary(requestedAt: requestedAt)
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        _ = try await timeline.pause(at: boundary)
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        try await finalizeCurrentSegment()
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        try await recovery.markPaused(now: Date())
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        // A user-visible pause is also a durable checkpoint. The finalized
        // media already lives in the recovery segment, but the project
        // generation must advance here as well so a paused project never
        // exposes stale timeline/media metadata until Stop or relaunch.
        try await saveProject(isIncomplete: true, failureCode: nil)
        guard state == .recording else { throw RecorderLiveSessionError.invalidState }
        state = .paused
    }

    func resume() async throws {
        await acquireLifecycleOperation()
        defer { releaseLifecycleOperation() }
        if state == .recording { return }
        guard state == .paused else { throw RecorderLiveSessionError.invalidState }
        do {
            try await recovery.markRecording(now: Date())
            guard state == .paused else { throw RecorderLiveSessionError.invalidState }
            state = .recording
            try await beginPendingSegment(timelineSegmentID: UUID())
            guard state == .recording else { throw RecorderLiveSessionError.invalidState }
            try await startCaptureSources()
            guard state == .recording else { throw RecorderLiveSessionError.invalidState }
            scheduleSegmentRotation()
        } catch {
            if state == .cancelled {
                await discardCancelledArtifacts()
            } else if state != .interrupted {
                await interrupt(failureCode: "capture-resume-failure")
            }
            throw error
        }
    }

    func acquireLifecycleOperation() async {
        if !lifecycleOperationIsActive {
            lifecycleOperationIsActive = true
            return
        }
        await withCheckedContinuation { continuation in
            lifecycleOperationWaiters.append(continuation)
        }
    }

    func releaseLifecycleOperation() {
        guard !lifecycleOperationWaiters.isEmpty else {
            lifecycleOperationIsActive = false
            return
        }
        lifecycleOperationWaiters.removeFirst().resume()
    }
}
