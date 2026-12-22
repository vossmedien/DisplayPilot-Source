@preconcurrency import AVFoundation
import AudioToolbox
import CoreMedia
import Foundation
import RecorderCapture

struct RecorderSegmentWriterMetrics: Equatable, Sendable {
    var firstTimestamp: CMTime?
    var lastTimestamp: CMTime?
    var writtenBytes: Int64
    var droppedScreenFrames: Int64
    var droppedNonScreenSamples: Int64
    var systemAudioLevel: Double
    var microphoneLevel: Double
}

enum RecorderSegmentWriterError: LocalizedError {
    case couldNotCreate(String)
    case couldNotStart(String)
    case appendFailed(String)
    case finishFailed(String)
    case noSamples

    var errorDescription: String? {
        switch self {
        case .couldNotCreate:
            L10n.string("recorder.writer.create", "Ein Mediensegment konnte nicht vorbereitet werden.")
        case .couldNotStart:
            L10n.string("recorder.writer.start", "Der Hardware-Encoder konnte nicht gestartet werden.")
        case .appendFailed:
            L10n.string("recorder.writer.append", "Ein Mediensegment konnte nicht fortgeschrieben werden.")
        case .finishFailed:
            L10n.string("recorder.writer.finish", "Ein Mediensegment konnte nicht finalisiert werden.")
        case .noSamples:
            L10n.string("recorder.writer.empty", "Die Aufnahmequelle hat keine verwertbaren Medien geliefert.")
        }
    }
}

actor RecorderSegmentMediaWriter {
    struct Sink {
        var role: CaptureArtifactRole
        var writer: AVAssetWriter
        var input: AVAssetWriterInput
        var hasAppendedSample = false
    }

    private let workspace: CaptureSegmentWorkspace
    private let fileManager = FileManager()
    private(set) var sinks: [CaptureStreamKind: Sink]
    private(set) var sessionStartTime: CMTime?
    private var lastTimestamp: CMTime?
    private(set) var lastScreenSample: CaptureMediaSample?
    private var droppedScreenFrames: Int64 = 0
    private var droppedNonScreenSamples: Int64 = 0
    private var systemAudioLevel = 0.0
    private var microphoneLevel = 0.0

    init(
        workspace: CaptureSegmentWorkspace,
        encoding: CaptureEncodingPlan,
        streams: Set<CaptureStreamKind>,
        cameraDimensions: CaptureDimensions? = nil
    ) throws {
        self.workspace = workspace
        var sinks: [CaptureStreamKind: Sink] = [:]
        if streams.contains(.screen) {
            sinks[.screen] = try Self.makeSink(
                role: .screenVideo,
                mediaType: .video,
                outputSettings: AssetWriterSettingsFactory.videoSettings(for: encoding),
                workspace: workspace
            )
        }
        if streams.contains(.systemAudio) {
            sinks[.systemAudio] = try Self.makeSink(
                role: .systemAudio,
                mediaType: .audio,
                outputSettings: AssetWriterSettingsFactory.audioSettings(
                    bitRate: encoding.audioBitRate,
                    channelCount: 2
                ),
                workspace: workspace
            )
        }
        if streams.contains(.microphone) {
            sinks[.microphone] = try Self.makeSink(
                role: .microphoneAudio,
                mediaType: .audio,
                outputSettings: AssetWriterSettingsFactory.audioSettings(
                    bitRate: encoding.audioBitRate,
                    channelCount: 1
                ),
                workspace: workspace
            )
        }
        if streams.contains(.camera) {
            let cameraEncoding: CaptureEncodingPlan
            if let cameraDimensions {
                cameraEncoding = CaptureEncodingPlan(
                    dimensions: cameraDimensions,
                    frameRate: encoding.frameRate,
                    videoCodec: encoding.videoCodec,
                    videoBitRate: min(encoding.videoBitRate, 20_000_000),
                    audioBitRate: encoding.audioBitRate,
                    keyFrameIntervalSeconds: encoding.keyFrameIntervalSeconds,
                    cursorCapture: .hidden,
                    microphoneDeviceID: nil,
                    cameraDeviceID: encoding.cameraDeviceID
                )
            } else {
                cameraEncoding = encoding
            }
            sinks[.camera] = try Self.makeSink(
                role: .cameraVideo,
                mediaType: .video,
                outputSettings: AssetWriterSettingsFactory.videoSettings(for: cameraEncoding),
                workspace: workspace
            )
        }
        guard !sinks.isEmpty else { throw RecorderSegmentWriterError.couldNotCreate("no-streams") }
        self.sinks = sinks
    }

    func append(_ sample: CaptureMediaSample) throws {
        guard var sink = sinks[sample.stream] else { return }
        let timestamp = sample.presentationTimestamp
        guard timestamp.isValid, timestamp.isNumeric, timestamp >= .zero else {
            recordDrop(for: sample.stream)
            return
        }
        if sessionStartTime == nil {
            guard sample.stream == .screen else {
                recordDrop(for: sample.stream)
                return
            }
            try startAll(at: timestamp)
            sessionStartTime = timestamp
        } else if let sessionStartTime, timestamp < sessionStartTime {
            recordDrop(for: sample.stream)
            return
        }
        guard sink.writer.status == .writing else {
            throw RecorderSegmentWriterError.appendFailed(sink.role.rawValue)
        }
        guard sink.input.isReadyForMoreMediaData else {
            recordDrop(for: sample.stream)
            return
        }
        guard sink.input.append(sample.sampleBuffer) else {
            throw RecorderSegmentWriterError.appendFailed(sink.role.rawValue)
        }
        sink.hasAppendedSample = true
        sinks[sample.stream] = sink
        if sample.stream == .screen { lastScreenSample = sample }
        if let lastTimestamp {
            if timestamp > lastTimestamp { self.lastTimestamp = timestamp }
        } else {
            lastTimestamp = timestamp
        }
        switch sample.stream {
        case .systemAudio:
            systemAudioLevel = RecorderAudioMeter.normalizedLevel(sample.sampleBuffer)
        case .microphone:
            microphoneLevel = RecorderAudioMeter.normalizedLevel(sample.sampleBuffer)
        default:
            break
        }
    }

    func lastScreenFrame() -> CaptureMediaSample? { lastScreenSample }

    func finish(endingAt endTime: CMTime? = nil) async throws -> Set<CaptureArtifactRole> {
        guard sessionStartTime != nil else {
            sinks.values.forEach { $0.writer.cancelWriting() }
            throw RecorderSegmentWriterError.noSamples
        }
        if let endTime { try extend(to: endTime) }
        lastScreenSample = nil
        var roles = Set<CaptureArtifactRole>()
        for key in sinks.keys {
            guard let sink = sinks[key] else { continue }
            sink.input.markAsFinished()
        }
        for sink in sinks.values {
            if sink.hasAppendedSample {
                await sink.writer.finishWriting()
                guard sink.writer.status == .completed else {
                    throw RecorderSegmentWriterError.finishFailed(sink.role.rawValue)
                }
                roles.insert(sink.role)
            } else {
                sink.writer.cancelWriting()
                try? fileManager.removeItem(at: workspace.artifactURL(for: sink.role))
            }
        }
        guard roles.contains(.screenVideo) else { throw RecorderSegmentWriterError.noSamples }
        return roles
    }

    func cancel() {
        for sink in sinks.values { sink.writer.cancelWriting() }
    }

    func recordRejectedSample(stream: CaptureStreamKind) {
        recordDrop(for: stream)
    }

    func metrics() -> RecorderSegmentWriterMetrics {
        let bytes = sinks.values.reduce(Int64(0)) { partial, sink in
            let attributes = try? fileManager.attributesOfItem(
                atPath: workspace.artifactURL(for: sink.role).path
            )
            return partial + ((attributes?[.size] as? NSNumber)?.int64Value ?? 0)
        }
        return RecorderSegmentWriterMetrics(
            firstTimestamp: sessionStartTime,
            lastTimestamp: lastTimestamp,
            writtenBytes: bytes,
            droppedScreenFrames: droppedScreenFrames,
            droppedNonScreenSamples: droppedNonScreenSamples,
            systemAudioLevel: systemAudioLevel,
            microphoneLevel: microphoneLevel
        )
    }

    private func recordDrop(for stream: CaptureStreamKind) {
        if stream == .screen {
            droppedScreenFrames += 1
        } else {
            droppedNonScreenSamples += 1
        }
    }


}
