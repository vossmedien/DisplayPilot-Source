import Foundation

final class ClipboardTextExpansionEventState: @unchecked Sendable {
    private let lock = NSLock()
    private var matcher = ClipboardTextExpansionMatcher()
    private var destination: ClipboardTextExpansionDestination?
    private var allowsExpansion = false
    private var generation: UInt64 = 0
    private var pendingToken: UInt64?
    private var isSynthesizing = false

    func configure(keywords: [ClipboardTextExpansionKeyword]) {
        withLock {
            matcher.configure(keywords: keywords)
            invalidatePendingMatch()
        }
    }

    func updateDestination(_ value: ClipboardTextExpansionDestination?, allowsExpansion: Bool) {
        withLock {
            destination = value
            self.allowsExpansion = allowsExpansion
            matcher.reset()
            invalidatePendingMatch()
        }
    }

    func invalidateFocusedElement() {
        withLock {
            allowsExpansion = false
            matcher.reset()
            invalidatePendingMatch()
        }
    }

    func ingest(_ characters: String) -> ClipboardTextExpansionTrigger? {
        withLock {
            generation &+= 1
            pendingToken = nil
            guard !isSynthesizing, allowsExpansion, let destination,
                  let match = matcher.ingest(characters)
            else { return nil }
            let token = generation
            pendingToken = token
            matcher.reset()
            return ClipboardTextExpansionTrigger(keyword: match, destination: destination, token: token)
        }
    }

    func deleteBackward() {
        withLock {
            generation &+= 1
            pendingToken = nil
            guard !isSynthesizing else { return }
            matcher.deleteBackward()
        }
    }

    func resetForUserInput() {
        withLock {
            generation &+= 1
            matcher.reset()
            pendingToken = nil
        }
    }

    func claim(_ trigger: ClipboardTextExpansionTrigger) -> Bool {
        withLock {
            guard !isSynthesizing,
                  pendingToken == trigger.token,
                  destination == trigger.destination
            else { return false }
            pendingToken = nil
            isSynthesizing = true
            return true
        }
    }

    func cancel(_ trigger: ClipboardTextExpansionTrigger) {
        withLock {
            if pendingToken == trigger.token { pendingToken = nil }
        }
    }

    func finishSynthesis() {
        withLock {
            isSynthesizing = false
            matcher.reset()
            pendingToken = nil
        }
    }

    func reset() {
        withLock {
            destination = nil
            allowsExpansion = false
            matcher.reset()
            invalidatePendingMatch()
            isSynthesizing = false
        }
    }

    private func invalidatePendingMatch() {
        generation &+= 1
        pendingToken = nil
    }

    private func withLock<Result>(_ operation: () -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return operation()
    }
}
