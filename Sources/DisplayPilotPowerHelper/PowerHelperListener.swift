import DisplayPilotPowerIPC
import Foundation

final class PowerHelperListener: NSObject, NSXPCListenerDelegate {
    let coordinator: PowerLeaseCoordinator
    private let clientRequirement: String

    init(coordinator: PowerLeaseCoordinator, appIdentifier: String) throws {
        self.coordinator = coordinator
        clientRequirement = try PowerHelperIdentity.requirement(identifier: appIdentifier)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier >= 501 else { return false }
        let connectionID = UUID()
        let lifetime = PowerConnectionLifetime()
        let worker = PowerHelperConnection(
            coordinator: coordinator, owner: connection.effectiveUserIdentifier, connectionID: connectionID, lifetime: lifetime
        )
        // Foundation validates the live peer on every message, avoiding a PID/code-path TOCTOU check.
        connection.setCodeSigningRequirement(clientRequirement)
        connection.exportedInterface = NSXPCInterface(with: PowerHelperXPCProtocol.self)
        connection.exportedObject = worker
        connection.invalidationHandler = { [coordinator] in
            lifetime.invalidate()
            coordinator.disconnected(connectionID)
        }
        connection.interruptionHandler = { [coordinator] in
            lifetime.invalidate()
            coordinator.disconnected(connectionID)
        }
        connection.resume()
        return true
    }
}

private final class PowerHelperConnection: NSObject, PowerHelperXPCProtocol {
    private let coordinator: PowerLeaseCoordinator
    private let owner: uid_t
    private let connectionID: UUID
    private let lifetime: PowerConnectionLifetime

    init(coordinator: PowerLeaseCoordinator, owner: uid_t, connectionID: UUID, lifetime: PowerConnectionLifetime) {
        self.coordinator = coordinator
        self.owner = owner
        self.connectionID = connectionID
        self.lifetime = lifetime
    }

    func perform(_ request: Data, withReply reply: @escaping (Data) -> Void) {
        let response = PowerXPCReply(reply)
        coordinator.perform(request, owner: owner, connectionID: connectionID, isConnected: { [lifetime] in lifetime.isConnected }) {
            response.send($0)
        }
    }
}

/// Foundation's one-shot reply block is safe to hand to the helper's serial worker queue.
private final class PowerXPCReply: @unchecked Sendable {
    private let body: (Data) -> Void
    init(_ body: @escaping (Data) -> Void) { self.body = body }
    func send(_ data: Data) { body(data) }
}

private final class PowerConnectionLifetime: @unchecked Sendable {
    private let lock = NSLock()
    private var connected = true
    var isConnected: Bool { lock.lock(); defer { lock.unlock() }; return connected }
    func invalidate() { lock.lock(); connected = false; lock.unlock() }
}
