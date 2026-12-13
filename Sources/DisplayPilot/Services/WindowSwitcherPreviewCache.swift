import AppKit
import Foundation
final class WindowSwitcherPreviewCache: @unchecked Sendable {
    static let maximumCostBytes = 48 * 1_024 * 1_024

    private final class EntryBox {
        let image: NSImage
        let capturedAt: Date
        let costBytes: Int

        init(image: NSImage, capturedAt: Date, costBytes: Int) {
            self.image = image
            self.capturedAt = capturedAt
            self.costBytes = costBytes
        }
    }

    private struct Metadata {
        let capturedAt: Date
        let costBytes: Int
        var accessOrder: UInt64
    }
    private var entries: [WindowSwitcherPreviewCacheKey: EntryBox] = [:]
    private let lock = NSLock()
    private let byteLimit: Int
    private let ttl: TimeInterval
    private let maxStaleAge: TimeInterval
    private let telemetry = WindowSwitcherPreviewTelemetry()
    private var metadata: [WindowSwitcherPreviewCacheKey: Metadata] = [:]
    private var storedBytes = 0
    private var accessOrder: UInt64 = 0

    init(
        byteLimit: Int = WindowSwitcherPreviewCache.maximumCostBytes,
        ttl: TimeInterval = 60,
        maxStaleAge: TimeInterval = 300
    ) {
        self.byteLimit = min(
            max(byteLimit, 1),
            WindowSwitcherPreviewCache.maximumCostBytes
        )
        let resolvedTTL = max(ttl, 0)
        self.ttl = resolvedTTL
        self.maxStaleAge = max(maxStaleAge, resolvedTTL)
    }
    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return metadata.isEmpty
    }
    func lookup(
        for key: WindowSwitcherPreviewCacheKey,
        now: Date = Date()
    ) -> WindowSwitcherPreviewCacheLookup? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key],
              var record = metadata[key]
        else {
            removeLocked(key)
            telemetry.recordLookup(hit: false)
            return nil
        }

        let age = max(now.timeIntervalSince(entry.capturedAt), 0)
        guard age <= maxStaleAge else {
            removeLocked(key)
            telemetry.recordLookup(hit: false)
            telemetry.recordEviction()
            return nil
        }

        accessOrder &+= 1
        record.accessOrder = accessOrder
        metadata[key] = record
        telemetry.recordLookup(hit: true)
        return age <= ttl ? .fresh(entry.image) : .stale(entry.image)
    }

    func insert(
        _ image: NSImage,
        for key: WindowSwitcherPreviewCacheKey,
        capturedAt: Date = Date()
    ) {
        let costBytes = max(WindowSwitcherImageByteMeasurement.bytes(in: image), 1)
        lock.lock()
        defer { lock.unlock() }
        guard costBytes <= byteLimit else {
            telemetry.recordEviction()
            return
        }
        removeLocked(key)
        makeRoomLocked(for: costBytes)

        accessOrder &+= 1
        metadata[key] = Metadata(
            capturedAt: capturedAt,
            costBytes: costBytes,
            accessOrder: accessOrder
        )
        storedBytes += costBytes
        entries[key] = EntryBox(
            image: image,
            capturedAt: capturedAt,
            costBytes: costBytes
        )
    }

    @discardableResult
    func remove(_ key: WindowSwitcherPreviewCacheKey) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let containedKey = metadata[key] != nil
        removeLocked(key)
        return containedKey
    }
    func remove(processIdentifier: pid_t) { removeAll { $0.processIdentifier == processIdentifier } }

    func retainOnly(_ keys: Set<WindowSwitcherPreviewCacheKey>) {
        removeAll { !keys.contains($0) }
    }
    func pruneExpired(now: Date = Date()) {
        lock.lock()
        let expiredKeys = metadata.compactMap { key, value in
            now.timeIntervalSince(value.capturedAt) > maxStaleAge ? key : nil
        }
        for key in expiredKeys {
            removeLocked(key)
            telemetry.recordEviction()
        }
        lock.unlock()
    }

    func purge() {
        lock.lock()
        entries.removeAll(keepingCapacity: false)
        metadata.removeAll(keepingCapacity: false)
        storedBytes = 0
        telemetry.recordPurge()
        lock.unlock()
    }

    func recordCaptureAttempts(_ count: Int) {
        telemetry.recordCaptureAttempts(count)
    }
    func recordCaptureCompletions(_ count: Int) {
        telemetry.recordCaptureCompletions(count)
    }

    func recordCancellation() {
        telemetry.recordCancellation()
    }

    func recordVisibleLatency(
        _ milliseconds: UInt64,
        path: WindowSwitcherPreviewVisibilityPath
    ) {
        telemetry.recordVisibleLatency(milliseconds, path: path)
    }

    func metrics(now: Date = Date()) -> WindowSwitcherPreviewCacheMetrics {
        lock.lock()
        defer { lock.unlock() }
        let oldestAge = metadata.values.map {
            max(now.timeIntervalSince($0.capturedAt), 0)
        }.max() ?? 0
        let counters = telemetry.snapshot()
        return WindowSwitcherPreviewCacheMetrics(
            byteLimit: byteLimit,
            storedBytes: storedBytes,
            entryCount: metadata.count,
            ttlSeconds: ttl,
            maxStaleAgeSeconds: maxStaleAge,
            oldestEntryAgeSeconds: oldestAge,
            hits: counters.hits,
            misses: counters.misses,
            captureAttempts: counters.captureAttempts,
            captureCompletions: counters.captureCompletions,
            cancellations: counters.cancellations,
            evictions: counters.evictions,
            purges: counters.purges,
            cachedVisibleSamples: counters.cachedVisibleSamples,
            cachedVisibleLatencyMilliseconds: counters.cachedVisibleLatencyMilliseconds,
            coldVisibleSamples: counters.coldVisibleSamples,
            coldVisibleLatencyMilliseconds: counters.coldVisibleLatencyMilliseconds
        )
    }

    private func removeAll(
        where shouldRemove: (WindowSwitcherPreviewCacheKey) -> Bool
    ) {
        lock.lock()
        let keys = metadata.keys.filter(shouldRemove)
        for key in keys { removeLocked(key) }
        lock.unlock()
    }

    private func makeRoomLocked(for incomingCost: Int) {
        while storedBytes > byteLimit - incomingCost,
              let oldest = metadata.min(by: {
                  $0.value.accessOrder < $1.value.accessOrder
              })?.key {
            removeLocked(oldest)
            telemetry.recordEviction()
        }
    }

    private func removeLocked(_ key: WindowSwitcherPreviewCacheKey) {
        entries.removeValue(forKey: key)
        if let removed = metadata.removeValue(forKey: key) {
            storedBytes = max(storedBytes - removed.costBytes, 0)
        }
    }
}
