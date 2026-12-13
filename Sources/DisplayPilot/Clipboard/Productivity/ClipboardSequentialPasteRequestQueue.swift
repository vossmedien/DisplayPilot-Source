import Foundation

@MainActor
final class ClipboardSequentialPasteRequestQueue {
    typealias Token = UInt64
    typealias Action = @MainActor @Sendable (Token) async -> Void

    var isProcessing: Bool { drainTask != nil || !pendingActions.isEmpty }

    private var generation: Token = 0
    private var pendingActions: [Action] = []
    private var drainTask: Task<Void, Never>?

    func enqueue(_ action: @escaping Action) {
        pendingActions.append(action)
        startDrainIfNeeded()
    }

    func cancelAll() {
        generation &+= 1
        pendingActions.removeAll(keepingCapacity: false)
        drainTask?.cancel()
    }

    func allows(_ token: Token) -> Bool {
        token == generation && !Task.isCancelled
    }

    private func startDrainIfNeeded() {
        guard drainTask == nil, !pendingActions.isEmpty else { return }
        let token = generation
        drainTask = Task { [weak self] in
            guard let self else { return }
            await self.drain(token: token)
        }
    }

    private func drain(token: Token) async {
        defer {
            drainTask = nil
            startDrainIfNeeded()
        }
        while allows(token), !pendingActions.isEmpty {
            let action = pendingActions.removeFirst()
            await action(token)
        }
    }
}
