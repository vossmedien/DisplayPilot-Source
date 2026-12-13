import AppKit
import Foundation

enum WindowSwitcherPreviewCacheLookup {
    case fresh(NSImage)
    case stale(NSImage)

    var image: NSImage {
        switch self {
        case .fresh(let image), .stale(let image): image
        }
    }

    var needsRefresh: Bool {
        if case .stale = self { return true }
        return false
    }
}

struct WindowSwitcherPreviewCacheMetrics: Equatable, Sendable {
    let byteLimit: Int
    let storedBytes: Int
    let entryCount: Int
    let ttlSeconds: TimeInterval
    let maxStaleAgeSeconds: TimeInterval
    let oldestEntryAgeSeconds: TimeInterval
    let hits: UInt64
    let misses: UInt64
    let captureAttempts: UInt64
    let captureCompletions: UInt64
    let cancellations: UInt64
    let evictions: UInt64
    let purges: UInt64
    let cachedVisibleSamples: UInt64
    let cachedVisibleLatencyMilliseconds: UInt64?
    let coldVisibleSamples: UInt64
    let coldVisibleLatencyMilliseconds: UInt64?

    var hitRate: Double {
        let lookups = hits + misses
        return lookups == 0 ? 0 : Double(hits) / Double(lookups)
    }

    var privacySafeDescription: String {
        let hitRatePermille = UInt64((hitRate * 1_000).rounded())
        let cachedMilliseconds = cachedVisibleLatencyMilliseconds ?? 0
        let coldMilliseconds = coldVisibleLatencyMilliseconds ?? 0
        return "entries=\(entryCount) bytes=\(storedBytes) limit=\(byteLimit) " +
            "ttl=\(Int(ttlSeconds)) age=\(Int(oldestEntryAgeSeconds)) " +
            "hits=\(hits) misses=\(misses) hitRatePermille=\(hitRatePermille) " +
            "attempts=\(captureAttempts) completions=\(captureCompletions) " +
            "cancels=\(cancellations) evictions=\(evictions) purges=\(purges) " +
            "cachedSamples=\(cachedVisibleSamples) cachedMs=\(cachedMilliseconds) " +
            "coldSamples=\(coldVisibleSamples) coldMs=\(coldMilliseconds)"
    }
}

enum WindowSwitcherPreviewVisibilityPath: Sendable {
    case cached
    case cold
}
