import AVFoundation
import CoreMedia
import Foundation

public struct CaptureMediaSample: @unchecked Sendable {
    public let stream: CaptureStreamKind
    public let sampleBuffer: CMSampleBuffer

    public init(stream: CaptureStreamKind, sampleBuffer: CMSampleBuffer) {
        self.stream = stream
        self.sampleBuffer = sampleBuffer
    }

    public var presentationTimestamp: CMTime {
        CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
    }

    public var estimatedDataLength: Int {
        max(CMSampleBufferGetTotalSampleSize(sampleBuffer), 0)
    }
}

public protocol CaptureSampleConsuming: Sendable {
    func consume(_ sample: CaptureMediaSample) async throws
}

public protocol ScreenCaptureKitSessionAdapting: Sendable {
    func start() async throws
    func update(_ configuration: ValidatedCaptureConfiguration) async throws
    func stop() async throws
}

public protocol ScreenCaptureKitSessionBuilding: Sendable {
    func makeSession(
        configuration: ValidatedCaptureConfiguration,
        consumer: any CaptureSampleConsuming
    ) async throws -> any ScreenCaptureKitSessionAdapting
}

public enum CaptureAssetWriterStatus: String, Sendable {
    case idle
    case writing
    case finishing
    case completed
    case failed
    case cancelled
}

public protocol CaptureAssetWriterAdapting: Sendable {
    func status() async -> CaptureAssetWriterStatus
    func startSession(at sourceTime: CMTime) async throws
    func append(_ sample: CaptureMediaSample, mappedTime: CMTime) async throws
    func finish() async throws
    func cancel() async
}

public protocol CaptureAssetWriterBuilding: Sendable {
    func makeWriter(
        outputURL: URL,
        fileType: AVFileType,
        configuration: ValidatedCaptureConfiguration,
        streams: Set<CaptureStreamKind>
    ) async throws -> any CaptureAssetWriterAdapting
}

public enum CaptureAdapterError: Error, Equatable, Sendable {
    case sessionUnavailable
    case streamStopped(String)
    case writerCreationFailed(String)
    case writerNotReady(CaptureStreamKind)
    case appendFailed(CaptureStreamKind)
    case finishFailed(String)
}
