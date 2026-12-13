import Foundation

final class WindowSwitcherPreviewProducerRegistry: @unchecked Sendable {
    static let shared = WindowSwitcherPreviewProducerRegistry()

    private let lock = NSLock()
    private var tasks: [ObjectIdentifier: [UUID: Task<Void, Never>]] = [:]

    func startDetached(
        owner: AnyObject,
        operation: @escaping @Sendable () async -> Void
    ) -> Task<Void, Never> {
        let ownerID = ObjectIdentifier(owner)
        let token = UUID()
        lock.lock()
        cancelLocked(ownerID: ownerID)
        let task = Task.detached(priority: .utility) { [weak self] in
            await operation()
            self?.finish(ownerID: ownerID, token: token)
        }
        tasks[ownerID] = [token: task]
        lock.unlock()
        return task
    }

    func registerMainActorTask(
        _ task: Task<Void, Never>,
        owner: AnyObject,
        token: UUID
    ) {
        let ownerID = ObjectIdentifier(owner)
        lock.lock()
        cancelLocked(ownerID: ownerID)
        tasks[ownerID] = [token: task]
        lock.unlock()
    }

    func finish(owner: AnyObject, token: UUID) {
        finish(ownerID: ObjectIdentifier(owner), token: token)
    }

    func cancelAll(owner: AnyObject) {
        lock.lock()
        cancelLocked(ownerID: ObjectIdentifier(owner))
        lock.unlock()
    }

    private func finish(ownerID: ObjectIdentifier, token: UUID) {
        lock.lock()
        tasks[ownerID]?.removeValue(forKey: token)
        if tasks[ownerID]?.isEmpty == true { tasks.removeValue(forKey: ownerID) }
        lock.unlock()
    }

    private func cancelLocked(ownerID: ObjectIdentifier) {
        guard let activeTasks = tasks.removeValue(forKey: ownerID) else { return }
        for task in activeTasks.values { task.cancel() }
    }
}
