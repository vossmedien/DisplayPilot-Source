import Foundation

final class DeviceSyncMutationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0

    func capture() throws -> UInt64 {
        try Task.checkCancellation()
        return lock.withLock { generation }
    }

    func invalidate() {
        lock.withLock { generation &+= 1 }
    }

    func validate(_ candidate: UInt64) throws {
        try Task.checkCancellation()
        guard lock.withLock({ generation == candidate }) else {
            throw CancellationError()
        }
    }
}
