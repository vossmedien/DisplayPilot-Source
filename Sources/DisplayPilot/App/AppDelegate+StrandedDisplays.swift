import AppKit
import Combine

/// Runs one check after display changes have settled. A dock or wake reports
/// several changes while macOS still moves screens around.
@MainActor
final class StrandedDisplayRecoveryScheduler {
    static let shared = StrandedDisplayRecoveryScheduler()

    private let delay: Duration
    private var pending: Task<Void, Never>?

    init(delay: Duration = .seconds(3)) {
        self.delay = delay
    }

    func schedule(_ check: @escaping @MainActor () -> Void) {
        pending?.cancel()
        pending = Task { [delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            check()
        }
    }
}

extension AppDelegate {
    func observeStrandedDisplayRecovery() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification))
            .sink { @Sendable _ in
                DispatchQueue.main.async {
                    // Deliberately also while locked: without a lit display the
                    // user could not even unlock the Mac.
                    StrandedDisplayRecoveryScheduler.shared.schedule {
                        Task.detached(priority: .userInitiated) {
                            NativeDisplayClient().recoverStrandedDisplays()
                        }
                    }
                }
            }
            .store(in: &cancellables)
    }
}
