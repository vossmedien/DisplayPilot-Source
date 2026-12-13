import DisplayPilotPowerIPC
import Foundation

actor PowerHelperClient: PowerHelperMessaging {
    private var connection: NSXPCConnection?

    func send(_ request: PowerHelperRequest) async throws -> PowerHelperSnapshot {
        let connection = try currentConnection()
        let data = try JSONEncoder().encode(request)
        guard data.count <= PowerHelperLimits.maximumMessageBytes else { throw PowerHelperFailure.invalidRequest }
        do {
            let response: Data = try await withCheckedThrowingContinuation { continuation in
                let reply = PowerHelperReplyGate(continuation)
                guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
                    reply.complete(.failure(PowerHelperFailure.helperUnavailable))
                }) as? PowerHelperXPCProtocol else {
                    reply.complete(.failure(PowerHelperFailure.helperUnavailable))
                    return
                }
                proxy.perform(data) { reply.complete(.success($0)) }
                // A begin may perform several bounded pmset operations. The UI never waits synchronously.
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 40) {
                    // The resumed catch below invalidates the connection on its owning actor.
                    reply.complete(.failure(PowerHelperFailure.commandTimedOut))
                }
            }
            guard response.count <= PowerHelperLimits.maximumMessageBytes,
                  let snapshot = try? JSONDecoder().decode(PowerHelperSnapshot.self, from: response)
            else { throw PowerHelperFailure.invalidRequest }
            return snapshot
        } catch {
            if self.connection === connection { self.connection = nil }
            connection.invalidate()
            throw error
        }
    }

    func disconnect() {
        connection?.invalidate()
        connection = nil
    }

    private func currentConnection() throws -> NSXPCConnection {
        if let connection { return connection }
        let identifier = try PowerHelperIdentity.ownIdentifier()
        guard PowerHelperIdentity.appIdentifiers.contains(identifier), Bundle.main.bundleIdentifier == identifier else {
            throw PowerHelperFailure.signatureInvalid
        }
        let helperIdentifier = identifier + PowerHelperIdentity.helperSuffix
        let connection = NSXPCConnection(machServiceName: helperIdentifier, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: PowerHelperXPCProtocol.self)
        connection.setCodeSigningRequirement(try PowerHelperIdentity.requirement(identifier: helperIdentifier))
        connection.resume()
        self.connection = connection
        return connection
    }
}

private final class PowerHelperReplyGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, Error>?

    init(_ continuation: CheckedContinuation<Data, Error>) { self.continuation = continuation }

    @discardableResult
    func complete(_ result: Result<Data, Error>) -> Bool {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
        return pending != nil
    }
}
