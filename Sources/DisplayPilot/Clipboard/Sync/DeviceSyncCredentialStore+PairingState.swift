import Foundation

extension DeviceSyncCredentialStore {
    func savePendingJoin(
        _ value: DeviceSyncPendingJoin?,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {
            try Task.checkCancellation()
        }
    ) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try await savePendingJoinAssumingMutationLock(value, validating: mutationIsCurrent)
    }

    private func savePendingJoinAssumingMutationLock(
        _ value: DeviceSyncPendingJoin?,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {}
    ) async throws {
        try mutationIsCurrent()
        if let value {
            try await keyStore.setData(try encoder.encode(value), for: .deviceSyncPendingJoin)
        } else {
            try await keyStore.removeData(for: .deviceSyncPendingJoin)
        }
    }

    func pendingJoin() async throws -> DeviceSyncPendingJoin? {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try Task.checkCancellation()
        return try await pendingJoinAssumingMutationLock()
    }

    private func pendingJoinAssumingMutationLock() async throws -> DeviceSyncPendingJoin? {
        guard let data = try await keyStore.data(for: .deviceSyncPendingJoin) else { return nil }
        return try decoder.decode(DeviceSyncPendingJoin.self, from: data)
    }

    func clearPendingJoin(matching sessionIdentifier: String) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        guard let pending = try await pendingJoinAssumingMutationLock(),
              pending.sessionIdentifier == sessionIdentifier
        else { return }
        try await savePendingJoinAssumingMutationLock(nil)
    }

    func savePendingInvite(
        _ value: DeviceSyncPendingInvite?,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {
            try Task.checkCancellation()
        }
    ) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try await savePendingInviteAssumingMutationLock(value, validating: mutationIsCurrent)
    }

    private func savePendingInviteAssumingMutationLock(
        _ value: DeviceSyncPendingInvite?,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {}
    ) async throws {
        try mutationIsCurrent()
        if let value {
            try await keyStore.setData(try encoder.encode(value), for: .deviceSyncPendingInvite)
        } else {
            try await keyStore.removeData(for: .deviceSyncPendingInvite)
        }
    }

    func pendingInvite() async throws -> DeviceSyncPendingInvite? {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try Task.checkCancellation()
        return try await pendingInviteAssumingMutationLock()
    }

    private func pendingInviteAssumingMutationLock() async throws -> DeviceSyncPendingInvite? {
        guard let data = try await keyStore.data(for: .deviceSyncPendingInvite) else { return nil }
        return try decoder.decode(DeviceSyncPendingInvite.self, from: data)
    }

    func clearPendingInvite(matching sessionIdentifier: String) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        guard let pending = try await pendingInviteAssumingMutationLock(),
              pending.sessionIdentifier == sessionIdentifier
        else { return }
        try await savePendingInviteAssumingMutationLock(nil)
    }

    func clearGroup() async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try await clearGroupAssumingMutationLock()
    }

    private func clearGroupAssumingMutationLock() async throws {
        for identifier in [
            ClipboardKeyIdentifier.deviceSyncState,
            .deviceSyncPendingJoin,
            .deviceSyncPendingInvite,
            .deviceSyncMaster,
            .deviceSyncPreviousMaster,
            .deviceSyncNamingKey,
            .deviceSyncActivation
        ] {
            try await keyStore.removeData(for: identifier)
        }
    }

    func clearGroup(
        matching groupIdentifier: String,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {}
    ) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try mutationIsCurrent()
        guard let state = try await localStateAssumingMutationLock(),
              state.groupIdentifier == groupIdentifier
        else { return }
        try mutationIsCurrent()
        try await clearGroupAssumingMutationLock()
    }
}
