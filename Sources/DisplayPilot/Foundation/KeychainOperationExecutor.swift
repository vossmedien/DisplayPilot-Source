import Foundation

final class KeychainOperationExecutor: @unchecked Sendable {
    static let clipboardKeys = KeychainOperationExecutor(label: "clipboard-keys")
    static let extensionData = KeychainOperationExecutor(label: "extension-data")
    static let secureSettings = KeychainOperationExecutor(label: "secure-settings")

    private let queue: DispatchQueue

    private init(label: String) {
        queue = DispatchQueue(
            label: "de.vossmedien.DisplayPilot.keychain-io.\(label)",
            qos: .utility
        )
    }

    func perform<Value: Sendable>(
        _ operation: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result(catching: operation))
            }
        }
    }
}
