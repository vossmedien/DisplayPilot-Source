@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit
import AppKit
import CoreMedia
import Foundation
import RecorderCapture
import RecorderCore
import VideoToolbox

struct RecorderStreamOutputMetrics: Equatable, Sendable {
    var observedScreenFrames: Int64 = 0
    var droppedScreenFrames: Int64 = 0
    var droppedNonScreenSamples: Int64 = 0
}

private final class RecorderStreamDrainState: @unchecked Sendable {
    private let lock = NSLock()
    private var acceptsSamples = true
    private var pendingSamples = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var counters = RecorderStreamOutputMetrics()

    func offer(
        _ sample: CaptureMediaSample,
        to continuation: AsyncStream<CaptureMediaSample>.Continuation
    ) {
        var waitersToResume: [CheckedContinuation<Void, Never>] = []
        lock.lock()
        if sample.stream == .screen {
            counters.observedScreenFrames += 1
        }
        guard acceptsSamples else {
            recordDropLocked(for: sample.stream)
            lock.unlock()
            return
        }

        pendingSamples += 1
        switch continuation.yield(sample) {
        case .dropped(let droppedSample):
            // bufferingNewest replaced one pending item with this sample.
            pendingSamples -= 1
            recordDropLocked(for: droppedSample.stream)
        case .terminated:
            pendingSamples -= 1
        case .enqueued:
            break
        @unknown default:
            pendingSamples -= 1
            recordDropLocked(for: sample.stream)
        }
        if !acceptsSamples, pendingSamples == 0 {
            waitersToResume = waiters
            waiters.removeAll(keepingCapacity: true)
        }
        lock.unlock()
        waitersToResume.forEach { $0.resume() }
    }

    func completeSample() {
        var waitersToResume: [CheckedContinuation<Void, Never>] = []
        lock.lock()
        if pendingSamples > 0 {
            pendingSamples -= 1
        }
        if !acceptsSamples, pendingSamples == 0 {
            waitersToResume = waiters
            waiters.removeAll(keepingCapacity: true)
        }
        lock.unlock()
        waitersToResume.forEach { $0.resume() }
    }

    func reject(_ stream: CaptureStreamKind) {
        lock.withLock { recordDropLocked(for: stream) }
    }

    func resumeAccepting() {
        lock.withLock { acceptsSamples = true }
    }

    func suspendAndDrain() async {
        await withCheckedContinuation { continuation in
            var resumesImmediately = false
            lock.lock()
            acceptsSamples = false
            if pendingSamples == 0 {
                resumesImmediately = true
            } else {
                waiters.append(continuation)
            }
            lock.unlock()
            if resumesImmediately {
                continuation.resume()
            }
        }
    }

    func metrics() -> RecorderStreamOutputMetrics {
        lock.withLock { counters }
    }

    private func recordDropLocked(for stream: CaptureStreamKind) {
        if stream == .screen {
            counters.droppedScreenFrames += 1
        } else {
            counters.droppedNonScreenSamples += 1
        }
    }
}

final class RecorderStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate,
    AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    typealias SampleHandler = @Sendable (CaptureMediaSample) async -> Void
    typealias FailureHandler = @Sendable () async -> Void

    private struct SampleChannel {
        let continuation: AsyncStream<CaptureMediaSample>.Continuation
        let task: Task<Void, Never>
    }

    private let channels: [CaptureStreamKind: SampleChannel]
    private let drainState: RecorderStreamDrainState
    private let clockLock = NSLock()
    private var cameraSynchronizationClock: CMClock?
    let onFailure: FailureHandler

    func metrics() -> RecorderStreamOutputMetrics { drainState.metrics() }

    init(onSample: @escaping SampleHandler, onFailure: @escaping FailureHandler) {
        let drainState = RecorderStreamDrainState()
        var channels: [CaptureStreamKind: SampleChannel] = [:]
        for kind in Self.deliveredStreamKinds {
            var capturedContinuation: AsyncStream<CaptureMediaSample>.Continuation?
            let samples = AsyncStream<CaptureMediaSample>(
                bufferingPolicy: .bufferingNewest(Self.bufferCapacity(for: kind))
            ) { continuation in
                capturedContinuation = continuation
            }
            let task = Task.detached(priority: .userInitiated) {
                for await sample in samples {
                    guard !Task.isCancelled else { break }
                    await onSample(sample)
                    drainState.completeSample()
                }
            }
            channels[kind] = SampleChannel(
                continuation: capturedContinuation!,
                task: task
            )
        }
        self.channels = channels
        self.drainState = drainState
        self.onFailure = onFailure
        super.init()
    }

    func resumeAccepting() {
        drainState.resumeAccepting()
    }

    func suspendAndDrain() async {
        await drainState.suspendAndDrain()
    }

    func finish() {
        setCameraSynchronizationClock(nil)
        for channel in channels.values {
            channel.continuation.finish()
            channel.task.cancel()
        }
    }

    func setCameraSynchronizationClock(_ clock: CMClock?) {
        clockLock.withLock { cameraSynchronizationClock = clock }
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of outputType: SCStreamOutputType
    ) {
        let kind: CaptureStreamKind
        switch outputType {
        case .screen: kind = .screen
        case .audio: kind = .systemAudio
        case .microphone: kind = .microphone
        @unknown default: return
        }
        guard let synchronizationClock = stream.synchronizationClock else {
            rejectAndReportFailure(kind)
            return
        }
        offerNormalized(
            sampleBuffer,
            stream: kind,
            sourceClock: synchronizationClock
        )
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        _ = error
        Task { await onFailure() }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let synchronizationClock = clockLock.withLock({ cameraSynchronizationClock }) else {
            // Camera starts before the ScreenCaptureKit epoch so the device is
            // ready when the visible segment begins. Buffers delivered during
            // that short pre-roll intentionally have no bound common clock yet.
            drainState.reject(.camera)
            return
        }
        offerNormalized(
            sampleBuffer,
            stream: .camera,
            sourceClock: synchronizationClock
        )
    }

    private func offerNormalized(
        _ sampleBuffer: CMSampleBuffer,
        stream: CaptureStreamKind,
        sourceClock: CMClock
    ) {
        do {
            let normalized: CMSampleBuffer
            if stream == .screen,
               let displayTime = Self.screenDisplayTime(sampleBuffer) {
                normalized = try CaptureClockNormalizer.alignPresentationTime(
                    sampleBuffer,
                    to: CMClockMakeHostTimeFromSystemUnits(displayTime)
                )
            } else {
                normalized = try CaptureClockNormalizer.normalize(
                    sampleBuffer,
                    from: sourceClock
                )
            }
            offer(CaptureMediaSample(stream: stream, sampleBuffer: normalized))
        } catch {
            rejectAndReportFailure(stream)
        }
    }

    private static func screenDisplayTime(_ sampleBuffer: CMSampleBuffer) -> UInt64? {
        guard let attachmentArray = CMSampleBufferGetSampleAttachmentsArray(
            sampleBuffer,
            createIfNecessary: false
        ) as? [[SCStreamFrameInfo: Any]],
              let attachment = attachmentArray.first,
              let displayTime = attachment[.displayTime] as? UInt64,
              displayTime > 0
        else { return nil }
        return displayTime
    }

    private func rejectAndReportFailure(_ stream: CaptureStreamKind) {
        drainState.reject(stream)
        Task { await onFailure() }
    }

    func offer(_ sample: CaptureMediaSample) {
        guard sample.sampleBuffer.isValid else {
            drainState.reject(sample.stream)
            return
        }
        guard let channel = channels[sample.stream] else { return }
        drainState.offer(sample, to: channel.continuation)
    }

    /// Video buffers retain large IOSurface-backed frames, so they stay very
    /// small. Audio gets independent, larger queues and can no longer be
    /// displaced by a burst of screen or camera frames.
    private static func bufferCapacity(for stream: CaptureStreamKind) -> Int {
        switch stream {
        case .screen, .camera:
            6
        case .systemAudio, .microphone:
            128
        case .cursorEvents:
            1
        }
    }

    private static let deliveredStreamKinds: [CaptureStreamKind] = [
        .screen,
        .systemAudio,
        .microphone,
        .camera
    ]
}

final class RecorderCameraCapture: @unchecked Sendable {
    let dimensions: CaptureDimensions
    let session: AVCaptureSession
    let output: AVCaptureVideoDataOutput
    private let deviceID: String
    private let sessionQueue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.recorder.camera-session",
        qos: .userInitiated
    )
    private var failureObservers: [NSObjectProtocol] = []
    private var isRunning = false

    init(deviceID: String, receiver: RecorderStreamOutput) throws {
        guard let device = AVCaptureDevice(uniqueID: deviceID) else {
            throw CaptureConfigurationError.cameraUnavailable(deviceID)
        }
        let session = AVCaptureSession()
        let output = AVCaptureVideoDataOutput()
        session.beginConfiguration()
        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else {
                throw CaptureConfigurationError.cameraUnavailable(deviceID)
            }
            session.addInput(input)
            if session.canSetSessionPreset(.high) {
                session.sessionPreset = .high
            } else if session.canSetSessionPreset(.medium) {
                session.sessionPreset = .medium
            } else if session.canSetSessionPreset(.low) {
                session.sessionPreset = .low
            } else {
                throw CaptureConfigurationError.cameraUnavailable(deviceID)
            }
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            output.setSampleBufferDelegate(
                receiver,
                queue: DispatchQueue(label: "de.vossmedien.DisplayPilot.recorder.camera", qos: .userInitiated)
            )
            guard session.canAddOutput(output) else {
                throw CaptureConfigurationError.cameraUnavailable(deviceID)
            }
            session.addOutput(output)
            session.commitConfiguration()
        } catch {
            session.commitConfiguration()
            throw error
        }

        // Preset negotiation can change activeFormat. Size the writer from the
        // committed capture format, never from the device's previous format.
        let native = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        dimensions = CaptureDimensions(
            width: Self.evenDimension(native.width),
            height: Self.evenDimension(native.height)
        )
        self.deviceID = deviceID
        self.session = session
        self.output = output
        installFailureObservers(receiver: receiver, device: device)
    }

    deinit {
        for observer in failureObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async { [self] in
                guard !isRunning else {
                    continuation.resume(returning: ())
                    return
                }
                session.startRunning()
                guard session.isRunning else {
                    continuation.resume(
                        throwing: CaptureConfigurationError.cameraUnavailable(deviceID)
                    )
                    return
                }
                isRunning = true
                continuation.resume(returning: ())
            }
        }
    }

    func bindSynchronizationClock(to receiver: RecorderStreamOutput) throws {
        guard session.isRunning, let synchronizationClock = session.synchronizationClock else {
            throw CaptureClockNormalizerError.missingSynchronizationClock
        }
        receiver.setCameraSynchronizationClock(synchronizationClock)
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                guard isRunning else {
                    continuation.resume()
                    return
                }
                isRunning = false
                session.stopRunning()
                continuation.resume()
            }
        }
    }

    private static func evenDimension(_ value: Int32) -> Int {
        let positive = max(Int(value), 2)
        return max(positive - positive % 2, 2)
    }

    private func installFailureObservers(
        receiver: RecorderStreamOutput,
        device: AVCaptureDevice
    ) {
        let center = NotificationCenter.default
        let reportFailure = receiver.onFailure
        failureObservers = [
            center.addObserver(
                forName: AVCaptureSession.runtimeErrorNotification,
                object: session,
                queue: nil
            ) { _ in Task { await reportFailure() } },
            center.addObserver(
                forName: AVCaptureSession.wasInterruptedNotification,
                object: session,
                queue: nil
            ) { _ in Task { await reportFailure() } },
            center.addObserver(
                forName: AVCaptureDevice.wasDisconnectedNotification,
                object: device,
                queue: nil
            ) { _ in Task { await reportFailure() } }
        ]
    }
}
