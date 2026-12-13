import AppKit
import Combine

@MainActor
final class ClipboardShelfFocusRequests {
    private var generation: UInt64 = 0
    private var pendingTask: Task<Void, Never>?
    private weak var observedWindow: NSWindow?
    private var resignationObserver: AnyCancellable?

    @discardableResult
    func observeResignation(of window: NSWindow) -> Bool {
        guard observedWindow !== window else { return false }
        cancel()
        observedWindow = window
        // Invalidate on AppKit's notification delivery, before queued focus work
        // or the separate delayed shelf-dismissal check can run.
        resignationObserver = NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)
            .sink { [weak self, weak window] notification in
                guard let window, notification.object as? NSWindow === window else { return }
                self?.cancel()
            }
        return true
    }

    @discardableResult
    func schedule(
        after wait: @escaping @MainActor () async -> Void = { await Task.yield() },
        isEligible: @escaping @MainActor () -> Bool,
        focus: @escaping @MainActor () -> Void
    ) -> Task<Void, Never> {
        cancel()
        let requestGeneration = generation
        let task = Task { [weak self] in
            await wait()
            guard let self, !Task.isCancelled, self.generation == requestGeneration else { return }
            defer {
                if self.generation == requestGeneration { self.pendingTask = nil }
            }
            guard isEligible() else { return }
            focus()
        }
        pendingTask = task
        return task
    }

    func cancel() {
        generation &+= 1
        pendingTask?.cancel()
        pendingTask = nil
    }
}
