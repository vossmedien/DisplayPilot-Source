import Foundation

final class DeviceSyncCredentialMutationSerializer: @unchecked Sendable {
    private let lock = NSLock()
    private var isOccupied = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        await withCheckedContinuation { continuation in
            let resumesImmediately = lock.withLock { () -> Bool in
                guard !isOccupied else {
                    waiters.append(continuation)
                    return false
                }
                isOccupied = true
                return true
            }
            if resumesImmediately {
                continuation.resume()
            }
        }
    }

    func release() {
        let next = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            guard !waiters.isEmpty else {
                isOccupied = false
                return nil
            }
            return waiters.removeFirst()
        }
        next?.resume()
    }
}
