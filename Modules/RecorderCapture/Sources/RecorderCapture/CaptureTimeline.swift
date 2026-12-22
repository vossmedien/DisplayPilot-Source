import CoreMedia
import Foundation
import RecorderCore

public enum CaptureStreamKind: String, CaseIterable, Codable, Hashable, Sendable {
    case screen
    case systemAudio
    case microphone
    case camera
    case cursorEvents
}

public struct CaptureMonotonicTimestamp: Codable, Comparable, Equatable, Hashable, Sendable {
    public let nanoseconds: Int64

    public init(nanoseconds: Int64) throws {
        guard nanoseconds >= 0 else { throw CaptureTimelineError.invalidTimestamp(nanoseconds) }
        self.nanoseconds = nanoseconds
    }

    public init(_ time: CMTime) throws {
        guard time.isValid, !time.isIndefinite, time.isNumeric, time >= .zero else {
            throw CaptureTimelineError.invalidMediaTime
        }
        let converted = CMTimeConvertScale(time, timescale: 1_000_000_000, method: .roundTowardZero)
        guard converted.isValid, !converted.isIndefinite, converted.isNumeric, converted >= .zero else {
            throw CaptureTimelineError.invalidMediaTime
        }
        try self.init(nanoseconds: converted.value)
    }

    public static func < (lhs: CaptureMonotonicTimestamp, rhs: CaptureMonotonicTimestamp) -> Bool {
        lhs.nanoseconds < rhs.nanoseconds
    }

    private enum CodingKeys: String, CodingKey {
        case nanoseconds
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(nanoseconds: values.decode(Int64.self, forKey: .nanoseconds))
    }
}

public struct CaptureMappedTimestamp: Equatable, Sendable {
    public let source: CaptureMonotonicTimestamp
    public let sourceOffsetNanoseconds: Int64
    public let projectNanoseconds: Int64

    public init(
        source: CaptureMonotonicTimestamp,
        sourceOffsetNanoseconds: Int64,
        projectNanoseconds: Int64
    ) {
        self.source = source
        self.sourceOffsetNanoseconds = sourceOffsetNanoseconds
        self.projectNanoseconds = projectNanoseconds
    }

    public var sourceOffsetMilliseconds: Int64 { sourceOffsetNanoseconds / 1_000_000 }
    public var projectMilliseconds: Int64 { projectNanoseconds / 1_000_000 }
    public var projectTime: CMTime { CMTime(value: projectNanoseconds, timescale: 1_000_000_000) }
}

public struct CaptureTimelineSegment: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let index: Int
    public let sourceStartNanoseconds: Int64
    public var sourceEndNanoseconds: Int64?
    public let projectStartNanoseconds: Int64
    public var projectEndNanoseconds: Int64?

    public init(
        id: UUID = UUID(),
        index: Int,
        sourceStartNanoseconds: Int64,
        sourceEndNanoseconds: Int64? = nil,
        projectStartNanoseconds: Int64,
        projectEndNanoseconds: Int64? = nil
    ) {
        self.id = id
        self.index = index
        self.sourceStartNanoseconds = sourceStartNanoseconds
        self.sourceEndNanoseconds = sourceEndNanoseconds
        self.projectStartNanoseconds = projectStartNanoseconds
        self.projectEndNanoseconds = projectEndNanoseconds
    }

    public var projectRange: MillisecondRange? {
        guard let projectEndNanoseconds else { return nil }
        return try? MillisecondRange(
            startMs: projectStartNanoseconds / 1_000_000,
            endMs: projectEndNanoseconds / 1_000_000
        )
    }
}

public enum CaptureTimelineState: String, Codable, Sendable {
    case idle
    case recording
    case paused
    case stopped
}

public enum CaptureTimelineError: Error, Equatable, Sendable {
    case invalidTimestamp(Int64)
    case invalidMediaTime
    case invalidTransition(from: CaptureTimelineState, operation: String)
    case nonMonotonicBoundary(previous: Int64, candidate: Int64)
    case nonMonotonicSample(stream: CaptureStreamKind, previous: Int64, candidate: Int64)
    case sampleOutsideRecordingSegment(Int64)
    case segmentMissing(UUID)
    case arithmeticOverflow
}

public actor CaptureTimelineMapper {
    private var state: CaptureTimelineState = .idle
    private var segments: [CaptureTimelineSegment] = []
    private var currentSegmentIndex: Int?
    private var lastBoundaryNanoseconds: Int64?
    private var lastSourceByStream: [CaptureStreamKind: Int64] = [:]
    private var lastProjectByStream: [CaptureStreamKind: Int64] = [:]

    public init() {}

    @discardableResult
    public func start(
        id: UUID = UUID(),
        at timestamp: CaptureMonotonicTimestamp
    ) throws -> CaptureTimelineSegment {
        guard state == .idle else {
            throw CaptureTimelineError.invalidTransition(from: state, operation: "start")
        }
        let segment = CaptureTimelineSegment(
            id: id,
            index: 0,
            sourceStartNanoseconds: timestamp.nanoseconds,
            projectStartNanoseconds: 0
        )
        segments = [segment]
        currentSegmentIndex = 0
        lastBoundaryNanoseconds = timestamp.nanoseconds
        state = .recording
        return segment
    }

    public func map(
        _ timestamp: CaptureMonotonicTimestamp,
        stream: CaptureStreamKind
    ) throws -> CaptureMappedTimestamp {
        guard state == .recording, let currentSegmentIndex else {
            throw CaptureTimelineError.invalidTransition(from: state, operation: "map")
        }
        let segment = segments[currentSegmentIndex]
        guard timestamp.nanoseconds >= segment.sourceStartNanoseconds else {
            throw CaptureTimelineError.sampleOutsideRecordingSegment(timestamp.nanoseconds)
        }
        if let previous = lastSourceByStream[stream], timestamp.nanoseconds < previous {
            throw CaptureTimelineError.nonMonotonicSample(
                stream: stream,
                previous: previous,
                candidate: timestamp.nanoseconds
            )
        }
        let sourceOffset = timestamp.nanoseconds - segment.sourceStartNanoseconds
        let (projectNanoseconds, overflow) = segment.projectStartNanoseconds.addingReportingOverflow(sourceOffset)
        guard !overflow else { throw CaptureTimelineError.arithmeticOverflow }
        if let previousProject = lastProjectByStream[stream], projectNanoseconds < previousProject {
            throw CaptureTimelineError.nonMonotonicSample(
                stream: stream,
                previous: previousProject,
                candidate: projectNanoseconds
            )
        }
        lastSourceByStream[stream] = timestamp.nanoseconds
        lastProjectByStream[stream] = projectNanoseconds
        return CaptureMappedTimestamp(
            source: timestamp,
            sourceOffsetNanoseconds: sourceOffset,
            projectNanoseconds: projectNanoseconds
        )
    }

    @discardableResult
    public func pause(at timestamp: CaptureMonotonicTimestamp) throws -> CaptureTimelineSegment {
        guard state == .recording, let currentSegmentIndex else {
            throw CaptureTimelineError.invalidTransition(from: state, operation: "pause")
        }
        try validateBoundary(timestamp.nanoseconds)
        var segment = segments[currentSegmentIndex]
        guard timestamp.nanoseconds >= segment.sourceStartNanoseconds else {
            throw CaptureTimelineError.nonMonotonicBoundary(
                previous: segment.sourceStartNanoseconds,
                candidate: timestamp.nanoseconds
            )
        }
        let duration = timestamp.nanoseconds - segment.sourceStartNanoseconds
        let (projectEnd, overflow) = segment.projectStartNanoseconds.addingReportingOverflow(duration)
        guard !overflow else { throw CaptureTimelineError.arithmeticOverflow }
        segment.sourceEndNanoseconds = timestamp.nanoseconds
        segment.projectEndNanoseconds = projectEnd
        segments[currentSegmentIndex] = segment
        self.currentSegmentIndex = nil
        lastBoundaryNanoseconds = timestamp.nanoseconds
        state = .paused
        return segment
    }

    @discardableResult
    public func resume(
        id: UUID = UUID(),
        at timestamp: CaptureMonotonicTimestamp
    ) throws -> CaptureTimelineSegment {
        guard state == .paused else {
            throw CaptureTimelineError.invalidTransition(from: state, operation: "resume")
        }
        try validateBoundary(timestamp.nanoseconds)
        let projectStart = segments.last?.projectEndNanoseconds ?? 0
        let segment = CaptureTimelineSegment(
            id: id,
            index: segments.count,
            sourceStartNanoseconds: timestamp.nanoseconds,
            projectStartNanoseconds: projectStart
        )
        segments.append(segment)
        currentSegmentIndex = segments.indices.last
        lastBoundaryNanoseconds = timestamp.nanoseconds
        state = .recording
        return segment
    }

    @discardableResult
    public func stop(at timestamp: CaptureMonotonicTimestamp) throws -> CaptureTimelineSegment {
        guard state == .recording else {
            throw CaptureTimelineError.invalidTransition(from: state, operation: "stop")
        }
        let closed = try pause(at: timestamp)
        state = .stopped
        return closed
    }

    /// Closes the running segment and opens the next one without leaving the
    /// recording state, so capture sources can stay live. The boundary is
    /// floored to a whole millisecond of the segment so that the finalized
    /// asset, recovery manifest and project timeline meet without a gap.
    public func rollover(
        to id: UUID,
        at timestamp: CaptureMonotonicTimestamp
    ) throws -> (closed: CaptureTimelineSegment, opened: CaptureTimelineSegment) {
        guard state == .recording, let currentSegmentIndex else {
            throw CaptureTimelineError.invalidTransition(from: state, operation: "rollover")
        }
        var closed = segments[currentSegmentIndex]
        let elapsed = timestamp.nanoseconds - closed.sourceStartNanoseconds
        let duration = elapsed - elapsed % 1_000_000
        guard duration > 0 else {
            throw CaptureTimelineError.nonMonotonicBoundary(
                previous: closed.sourceStartNanoseconds,
                candidate: timestamp.nanoseconds
            )
        }
        let boundary = closed.sourceStartNanoseconds + duration
        let (projectEnd, overflow) = closed.projectStartNanoseconds.addingReportingOverflow(duration)
        guard !overflow else { throw CaptureTimelineError.arithmeticOverflow }
        closed.sourceEndNanoseconds = boundary
        closed.projectEndNanoseconds = projectEnd
        segments[currentSegmentIndex] = closed
        let opened = CaptureTimelineSegment(
            id: id,
            index: segments.count,
            sourceStartNanoseconds: boundary,
            projectStartNanoseconds: projectEnd
        )
        segments.append(opened)
        self.currentSegmentIndex = segments.indices.last
        lastBoundaryNanoseconds = boundary
        return (closed, opened)
    }

    public func currentState() -> CaptureTimelineState { state }

    public func snapshot() -> [CaptureTimelineSegment] { segments }

    /// Rebinds a just-closed segment to the finalized screen asset duration.
    /// This removes capture-start/stop latency while keeping subsequent pause-
    /// free project placement and every stream on the screen master clock.
    @discardableResult
    public func commitFinalizedDuration(
        segmentID: UUID,
        durationMs: Int64
    ) throws -> CaptureTimelineSegment {
        guard state == .paused || state == .stopped else {
            throw CaptureTimelineError.invalidTransition(
                from: state,
                operation: "commit-finalized-duration"
            )
        }
        guard durationMs > 0 else { throw CaptureTimelineError.arithmeticOverflow }
        guard let index = segments.firstIndex(where: { $0.id == segmentID }),
              index == segments.indices.last
        else { throw CaptureTimelineError.segmentMissing(segmentID) }
        let (durationNanoseconds, multiplyOverflow) = durationMs.multipliedReportingOverflow(by: 1_000_000)
        let (projectEndNanoseconds, addOverflow) = segments[index]
            .projectStartNanoseconds
            .addingReportingOverflow(durationNanoseconds)
        guard !multiplyOverflow, !addOverflow else {
            throw CaptureTimelineError.arithmeticOverflow
        }
        segments[index].projectEndNanoseconds = projectEndNanoseconds
        for stream in Array(lastProjectByStream.keys)
        where (lastProjectByStream[stream] ?? 0) > projectEndNanoseconds {
            lastProjectByStream[stream] = projectEndNanoseconds
        }
        return segments[index]
    }

    private func validateBoundary(_ candidate: Int64) throws {
        let latestSample = lastSourceByStream.values.max()
        let previous = [lastBoundaryNanoseconds, latestSample].compactMap { $0 }.max()
        if let previous, candidate < previous {
            throw CaptureTimelineError.nonMonotonicBoundary(previous: previous, candidate: candidate)
        }
    }
}
