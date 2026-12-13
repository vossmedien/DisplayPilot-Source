import Foundation

struct ClipboardPasteboardSnapshot: Equatable, Sendable {
    var changeCount: Int
    var representations: [ClipboardRepresentation]
    var pasteboardTypes: Set<String>
    var declaredSourceBundleIdentifier: String?
    var selfWriteToken: String?
    var observedAt: Date
}

struct ClipboardCopyIntent: Equatable, Sendable {
    enum Operation: String, Sendable {
        case copy
        case cut
    }

    var operation: Operation
    var source: ClipboardSource
    var occurredAt: Date
    var targetProcessIdentifier: Int32?
    var allowsCutConfirmation: Bool

    init(
        operation: Operation,
        source: ClipboardSource,
        occurredAt: Date,
        targetProcessIdentifier: Int32? = nil,
        allowsCutConfirmation: Bool = false
    ) {
        self.operation = operation
        self.source = source
        self.occurredAt = occurredAt
        self.targetProcessIdentifier = targetProcessIdentifier
        self.allowsCutConfirmation = allowsCutConfirmation
    }
}

// Content-free evidence retained briefly when a pasteboard poll wins the race
// against asynchronous source resolution for a Cmd-X observation.
struct RecentPasteboardChange: Equatable, Sendable {
    let changeCount: Int
    let previousChangeCount: Int?
    let observedAt: Date
    let sourceBundleIdentifier: String?
    let pasteboardTypes: Set<String>
    let hasRepresentations: Bool
    let isOwnWrite: Bool

    init(snapshot: ClipboardPasteboardSnapshot, source: ClipboardSource, previousChangeCount: Int?) {
        changeCount = snapshot.changeCount
        self.previousChangeCount = previousChangeCount
        observedAt = snapshot.observedAt
        sourceBundleIdentifier = source.bundleIdentifier
        pasteboardTypes = snapshot.pasteboardTypes
        hasRepresentations = !snapshot.representations.isEmpty
        isOwnWrite = snapshot.selfWriteToken != nil
    }

    func matches(_ intent: ClipboardCopyIntent, correlationSeconds: TimeInterval) -> Bool {
        let interval = observedAt.timeIntervalSince(intent.occurredAt)
        guard intent.operation == .cut,
              intent.allowsCutConfirmation,
              intent.targetProcessIdentifier != nil,
              let previousChangeCount,
              changeCount == previousChangeCount + 1,
              hasRepresentations,
              !isOwnWrite,
              let intendedBundleIdentifier = intent.source.bundleIdentifier,
              sourceBundleIdentifier == intendedBundleIdentifier,
              intendedBundleIdentifier.lowercased() != "com.apple.finder",
              interval >= 0,
              interval <= correlationSeconds
        else { return false }
        return true
    }
}

struct ClipboardMonitorConfiguration: Equatable, Sendable {
    var idlePollNanoseconds: UInt64
    var activePollNanoseconds: UInt64
    var activePollCount: Int
    var copyIntentCorrelationSeconds: TimeInterval

    init(
        idlePollNanoseconds: UInt64 = 250_000_000,
        activePollNanoseconds: UInt64 = 50_000_000,
        activePollCount: Int = 8,
        copyIntentCorrelationSeconds: TimeInterval = 1
    ) {
        self.idlePollNanoseconds = max(idlePollNanoseconds, 25_000_000)
        self.activePollNanoseconds = min(
            max(activePollNanoseconds, 25_000_000),
            self.idlePollNanoseconds
        )
        self.activePollCount = min(max(activePollCount, 1), 40)
        self.copyIntentCorrelationSeconds = max(copyIntentCorrelationSeconds, 0.1)
    }
}

struct ClipboardMonitorDiagnostics: Equatable, Sendable {
    var latestChangeCount: Int?
    var observedChangeCount: Int
    var unrecoverableIntermediateChangeCount: Int
}

enum ClipboardCaptureRuntimeState: Equatable, Sendable {
    case disabled
    case starting
    case monitoring
    case failed
}
