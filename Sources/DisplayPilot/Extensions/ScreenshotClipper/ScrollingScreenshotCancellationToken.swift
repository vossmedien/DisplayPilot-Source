import Foundation

final class ScrollingScreenshotCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.withLock { cancelled = true }
    }

    var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    func wait(milliseconds: Int) async -> Bool {
        var remaining = max(milliseconds, 0)
        while remaining > 0 {
            guard !isCancelled, !Task.isCancelled else { return false }
            let slice = min(remaining, 30)
            do { try await Task.sleep(for: .milliseconds(slice)) }
            catch { return false }
            remaining -= slice
        }
        return !isCancelled && !Task.isCancelled
    }
}
