import AVFoundation
import CoreMedia
import Foundation

public enum ExportMediaStream: String, CaseIterable, Codable, Hashable, Sendable {
    case video
    case systemAudio
    case microphone
    case cameraAudio
}

public struct ExportMediaSample: @unchecked Sendable {
    public let stream: ExportMediaStream
    public let sampleBuffer: CMSampleBuffer

    public init(stream: ExportMediaStream, sampleBuffer: CMSampleBuffer) {
        self.stream = stream
        self.sampleBuffer = sampleBuffer
    }

    public var presentationTimestamp: CMTime {
        CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
    }

    public var estimatedByteCount: Int {
        max(CMSampleBufferGetTotalSampleSize(sampleBuffer), 0)
    }
}

public enum ExportAdapterStatus: String, Codable, Equatable, Sendable {
    case idle
    case running
    case completed
    case failed
    case cancelled
}

public protocol AVAssetReaderAdapting: Sendable {
    func startReading() async throws
    func copyNextSample() async throws -> ExportMediaSample?
    func status() async -> ExportAdapterStatus
    func cancelReading() async
}

public protocol AVAssetReaderBuilding: Sendable {
    func makeReader(inputURL: URL) async throws -> any AVAssetReaderAdapting
}

public protocol AVAssetWriterAdapting: Sendable {
    func startWriting() async throws
    func append(_ sample: ExportMediaSample) async throws
    func finishWriting() async throws
    func status() async -> ExportAdapterStatus
    func cancelWriting() async
}

public protocol AVAssetWriterBuilding: Sendable {
    func makeWriter(
        outputURL: URL,
        profile: ValidatedExportProfile,
        audioMixPlan: AudioMixPlan?
    ) async throws -> any AVAssetWriterAdapting
}

public struct FastStartExportOptions: Equatable, Sendable {
    public let outputURL: URL
    public let format: ExportFormat
    public let shouldOptimizeForNetworkUse: Bool
    public let permitsOverwrite: Bool

    public init(
        outputURL: URL,
        format: ExportFormat,
        shouldOptimizeForNetworkUse: Bool,
        permitsOverwrite: Bool = false
    ) {
        self.outputURL = outputURL
        self.format = format
        self.shouldOptimizeForNetworkUse = shouldOptimizeForNetworkUse
        self.permitsOverwrite = permitsOverwrite
    }
}

public protocol AVAssetExportSessionAdapting: Sendable {
    func export(
        options: FastStartExportOptions,
        audioMixPlan: AudioMixPlan?
    ) async throws
    func status() async -> ExportAdapterStatus
    func cancelExport() async
}

public protocol AVAssetExportSessionBuilding: Sendable {
    func makeExportSession(
        inputURL: URL,
        presetName: String
    ) async throws -> any AVAssetExportSessionAdapting
}

public struct StreamingExportStatistics: Equatable, Sendable {
    public let sampleCount: Int64
    public let estimatedBytes: Int64

    public init(sampleCount: Int64, estimatedBytes: Int64) {
        self.sampleCount = sampleCount
        self.estimatedBytes = estimatedBytes
    }
}

public enum StreamingExportError: Error, Equatable, Sendable {
    case counterOverflow
    case readerDidNotComplete(ExportAdapterStatus)
    case writerDidNotComplete(ExportAdapterStatus)
}

public actor AssetReaderWriterStreamingExporter {
    public init() {}

    public func export(
        reader: any AVAssetReaderAdapting,
        writer: any AVAssetWriterAdapting,
        cancellation: any ExportCancellationChecking = TaskExportCancellationChecker()
    ) async throws -> StreamingExportStatistics {
        do {
            try cancellation.checkCancellation()
            try await reader.startReading()
            try await writer.startWriting()
            var sampleCount: Int64 = 0
            var estimatedBytes: Int64 = 0
            while let sample = try await reader.copyNextSample() {
                try cancellation.checkCancellation()
                try await writer.append(sample)
                let (nextSampleCount, sampleOverflow) = sampleCount.addingReportingOverflow(1)
                let (nextBytes, byteOverflow) = estimatedBytes.addingReportingOverflow(
                    Int64(sample.estimatedByteCount)
                )
                guard !sampleOverflow, !byteOverflow else {
                    throw StreamingExportError.counterOverflow
                }
                sampleCount = nextSampleCount
                estimatedBytes = nextBytes
            }
            let readerStatus = await reader.status()
            guard readerStatus == .completed else {
                throw StreamingExportError.readerDidNotComplete(readerStatus)
            }
            try cancellation.checkCancellation()
            try await writer.finishWriting()
            let writerStatus = await writer.status()
            guard writerStatus == .completed else {
                throw StreamingExportError.writerDidNotComplete(writerStatus)
            }
            return StreamingExportStatistics(
                sampleCount: sampleCount,
                estimatedBytes: estimatedBytes
            )
        } catch {
            await reader.cancelReading()
            await writer.cancelWriting()
            throw error
        }
    }
}

public enum ExportAdapterError: Error, Equatable, Sendable {
    case readerCreationFailed(String)
    case readerFailed(String)
    case writerCreationFailed(String)
    case writerBackPressure(ExportMediaStream)
    case writerFailed(String)
    case exportSessionUnavailable
    case exportSessionFailed(String)
}
