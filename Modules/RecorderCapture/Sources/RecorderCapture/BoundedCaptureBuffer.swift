import Foundation

public enum CaptureBufferOverflowPolicy: String, Codable, Sendable {
    case rejectNewest
    case dropOldest
}

public enum CaptureBufferOfferResult: Equatable, Sendable {
    case enqueued
    case droppedOldest(count: Int)
    case rejectedOversized
    case rejectedFull
    case rejectedClosed
}

public struct CaptureBufferMetrics: Equatable, Sendable {
    public let count: Int
    public let bufferedBytes: Int
    public let highWaterCount: Int
    public let highWaterBytes: Int
    public let droppedCount: Int
    public let rejectedCount: Int
    public let isClosed: Bool

    public init(
        count: Int,
        bufferedBytes: Int,
        highWaterCount: Int,
        highWaterBytes: Int,
        droppedCount: Int,
        rejectedCount: Int,
        isClosed: Bool
    ) {
        self.count = count
        self.bufferedBytes = bufferedBytes
        self.highWaterCount = highWaterCount
        self.highWaterBytes = highWaterBytes
        self.droppedCount = droppedCount
        self.rejectedCount = rejectedCount
        self.isClosed = isClosed
    }
}

public enum CaptureBufferError: Error, Equatable, Sendable {
    case invalidCapacity
    case invalidByteLimit
    case invalidEstimatedByteCount(Int)
}

public actor BoundedCaptureBuffer<Element: Sendable> {
    private struct Entry: Sendable {
        let element: Element
        let estimatedBytes: Int
    }

    private let maximumCount: Int
    private let maximumBytes: Int
    private let overflowPolicy: CaptureBufferOverflowPolicy
    private var entries: [Entry] = []
    private var head = 0
    private var bufferedBytes = 0
    private var highWaterCount = 0
    private var highWaterBytes = 0
    private var droppedCount = 0
    private var rejectedCount = 0
    private var isClosed = false

    public init(
        maximumCount: Int,
        maximumBytes: Int,
        overflowPolicy: CaptureBufferOverflowPolicy
    ) throws {
        guard maximumCount > 0 else { throw CaptureBufferError.invalidCapacity }
        guard maximumBytes > 0 else { throw CaptureBufferError.invalidByteLimit }
        self.maximumCount = maximumCount
        self.maximumBytes = maximumBytes
        self.overflowPolicy = overflowPolicy
        entries.reserveCapacity(maximumCount)
    }

    @discardableResult
    public func offer(_ element: Element, estimatedBytes: Int) throws -> CaptureBufferOfferResult {
        guard estimatedBytes >= 0 else {
            throw CaptureBufferError.invalidEstimatedByteCount(estimatedBytes)
        }
        guard !isClosed else {
            rejectedCount += 1
            return .rejectedClosed
        }
        guard estimatedBytes <= maximumBytes else {
            rejectedCount += 1
            return .rejectedOversized
        }

        let exceedsBounds = liveCount >= maximumCount || bufferedBytes > maximumBytes - estimatedBytes
        if exceedsBounds, overflowPolicy == .rejectNewest {
            rejectedCount += 1
            return .rejectedFull
        }

        var dropped = 0
        while liveCount >= maximumCount || bufferedBytes > maximumBytes - estimatedBytes {
            guard popEntry() != nil else { break }
            dropped += 1
        }
        droppedCount += dropped
        entries.append(Entry(element: element, estimatedBytes: estimatedBytes))
        bufferedBytes += estimatedBytes
        highWaterCount = max(highWaterCount, liveCount)
        highWaterBytes = max(highWaterBytes, bufferedBytes)
        return dropped == 0 ? .enqueued : .droppedOldest(count: dropped)
    }

    public func poll() -> Element? {
        popEntry()?.element
    }

    public func close(discardBufferedElements: Bool = false) {
        isClosed = true
        if discardBufferedElements {
            entries.removeAll(keepingCapacity: false)
            head = 0
            bufferedBytes = 0
        }
    }

    public func metrics() -> CaptureBufferMetrics {
        CaptureBufferMetrics(
            count: liveCount,
            bufferedBytes: bufferedBytes,
            highWaterCount: highWaterCount,
            highWaterBytes: highWaterBytes,
            droppedCount: droppedCount,
            rejectedCount: rejectedCount,
            isClosed: isClosed
        )
    }

    private var liveCount: Int { entries.count - head }

    private func popEntry() -> Entry? {
        guard head < entries.count else { return nil }
        let entry = entries[head]
        head += 1
        bufferedBytes -= entry.estimatedBytes
        compactIfNeeded()
        return entry
    }

    private func compactIfNeeded() {
        guard head >= 64, head * 2 >= entries.count else { return }
        entries.removeFirst(head)
        head = 0
    }
}
