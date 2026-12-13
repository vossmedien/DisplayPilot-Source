import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

struct ExtensionScreenFrame: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
    let sequence: UInt64
}

final class ExtensionScreenFrameReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var latestFrame: ExtensionScreenFrame?
    private var sequence: UInt64 = 0
    private let continuation: AsyncStream<ExtensionScreenFrame>.Continuation
    private let frames: AsyncStream<ExtensionScreenFrame>

    override init() {
        var capturedContinuation: AsyncStream<ExtensionScreenFrame>.Continuation?
        frames = AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            capturedContinuation = continuation
        }
        continuation = capturedContinuation!
        super.init()
    }

    func nextFrame(after sequence: UInt64? = nil) async throws -> ExtensionScreenFrame {
        if let latest = lockedLatestFrame(), sequence.map({ latest.sequence > $0 }) ?? true {
            return latest
        }
        guard let frame = await frames.first(where: { frame in
            sequence.map { frame.sequence > $0 } ?? true
        }) else {
            throw ExtensionScreenCaptureError.displayUnavailable
        }
        return frame
    }

    func latestSequence() -> UInt64 {
        lock.withLock { sequence }
    }

    func finish() {
        continuation.finish()
        lock.withLock { latestFrame = nil }
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of outputType: SCStreamOutputType
    ) {
        guard outputType == .screen,
              sampleBuffer.isValid,
              let pixelBuffer = sampleBuffer.imageBuffer
        else { return }
        let frame = lock.withLock {
            sequence &+= 1
            let frame = ExtensionScreenFrame(pixelBuffer: pixelBuffer, sequence: sequence)
            latestFrame = frame
            return frame
        }
        continuation.yield(frame)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        DisplayPilotLog.app.debug("Live extension capture stopped")
        finish()
    }

    private func lockedLatestFrame() -> ExtensionScreenFrame? {
        lock.withLock { latestFrame }
    }
}

final class ExtensionLiveScreenCaptureSession: @unchecked Sendable {
    let displayID: CGDirectDisplayID
    let displayBounds: CGRect
    private(set) var captureRect: CGRect

    private let receiver = ExtensionScreenFrameReceiver()
    private let outputQueue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.extension-live-capture",
        qos: .userInteractive
    )
    private let stream: SCStream
    private let configuration: SCStreamConfiguration
    private let displayPixelSize: CGSize
    private var isStopped = false

    init(display: SCDisplay, filter: SCContentFilter, captureRect: CGRect) throws {
        displayID = display.displayID
        displayBounds = CGDisplayBounds(display.displayID)
        displayPixelSize = CGSize(width: display.width, height: display.height)
        self.captureRect = captureRect

        let configuration = Self.colorStreamConfiguration()
        Self.apply(
            captureRect: captureRect,
            displayBounds: displayBounds,
            displayPixelSize: displayPixelSize,
            to: configuration
        )
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.queueDepth = 2
        configuration.showsCursor = false
        configuration.capturesAudio = false

        self.configuration = configuration
        stream = SCStream(filter: filter, configuration: configuration, delegate: receiver)
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: outputQueue)
    }

    static func colorStreamConfiguration() -> SCStreamConfiguration {
        SCStreamConfiguration(preset: .captureHDRStreamLocalDisplay)
    }

    func start() async throws {
        try await stream.startCapture()
    }

    func nextFrame() async throws -> ExtensionScreenFrame {
        try await receiver.nextFrame()
    }

    func updateCaptureRect(_ captureRect: CGRect) async throws -> ExtensionScreenFrame {
        let previousSequence = receiver.latestSequence()
        Self.apply(
            captureRect: captureRect,
            displayBounds: displayBounds,
            displayPixelSize: displayPixelSize,
            to: configuration
        )
        try await stream.updateConfiguration(configuration)
        self.captureRect = captureRect
        return try await receiver.nextFrame(after: previousSequence)
    }

    func stop() async {
        guard !isStopped else { return }
        isStopped = true
        let gate = ExtensionScreenCaptureStopGate()
        let completed = await gate.wait(timeout: 0.5) { [stream] completion in
            stream.stopCapture { _ in completion() }
        }
        if !completed {
            DisplayPilotLog.app.debug("Live extension capture stop timed out")
        }
        receiver.finish()
    }

    private static func apply(
        captureRect: CGRect,
        displayBounds: CGRect,
        displayPixelSize: CGSize,
        to configuration: SCStreamConfiguration
    ) {
        let scaleX = max(displayPixelSize.width / max(displayBounds.width, 1), 1)
        let scaleY = max(displayPixelSize.height / max(displayBounds.height, 1), 1)
        configuration.sourceRect = CGRect(
            x: captureRect.minX - displayBounds.minX,
            y: captureRect.minY - displayBounds.minY,
            width: captureRect.width,
            height: captureRect.height
        )
        configuration.width = max(Int((captureRect.width * scaleX).rounded(.up)), 1)
        configuration.height = max(Int((captureRect.height * scaleY).rounded(.up)), 1)
    }
}
