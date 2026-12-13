import Foundation

extension DeviceSyncCredentialStore {
    func persistWithRollback(
        _ replacements: [(ClipboardKeyIdentifier, Data)],
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void
    ) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try mutationIsCurrent()
        try await persistWithRollbackAssumingMutationLock(
            replacements,
            validating: mutationIsCurrent
        )
    }

    func persistWithRollbackAssumingMutationLock(
        _ replacements: [(ClipboardKeyIdentifier, Data)],
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void
    ) async throws {
        var originals: [(ClipboardKeyIdentifier, Data?)] = []
        for (identifier, _) in replacements {
            originals.append((identifier, try await keyStore.data(for: identifier)))
        }
        var attempted: [ClipboardKeyIdentifier] = []
        do {
            for (identifier, data) in replacements {
                try mutationIsCurrent()
                attempted.append(identifier)
                try await keyStore.setData(data, for: identifier)
            }
            try mutationIsCurrent()
        } catch {
            for identifier in attempted.reversed() {
                let original = originals.first { $0.0 == identifier }?.1
                if let original {
                    try? await keyStore.setData(original, for: identifier)
                } else {
                    try? await keyStore.removeData(for: identifier)
                }
            }
            throw error
        }
    }
}
