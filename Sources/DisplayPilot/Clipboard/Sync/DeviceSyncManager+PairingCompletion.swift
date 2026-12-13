import Foundation

extension DeviceSyncManager {
    func completePendingJoin() async throws -> DeviceSyncLocalState? {
        let mutation = try mutationGate.capture()
        guard let pending = try await credentials.pendingJoin() else { return nil }
        guard pending.expiresAt > Date() else {
            try await credentials.clearPendingJoin(matching: pending.sessionIdentifier)
            throw DeviceSyncError.pairingExpired
        }
        let api = try requiredAPI()
        let response: DeviceSyncPairingStatusResponse = try await api.send(
            path: "v1/sync/pairing/status",
            body: DeviceSyncPairingStatusRequest(
                sessionIdentifier: pending.sessionIdentifier,
                joinReceipt: pending.joinReceipt
            ),
            authorization: .none
        )
        guard response.status == .approved else { return nil }
        guard let groupIdentifier = response.groupIdentifier,
              let keyEpoch = response.keyEpoch,
              let envelope = response.keyEnvelope
        else { throw DeviceSyncError.invalidServerResponse }
        let identity = try await credentials.identity()
        let bundle = try DeviceSyncPairingCrypto.unwrap(
            envelope,
            localAgreementPrivateKey: identity.agreementPrivateKey,
            groupIdentifier: groupIdentifier,
            keyEpoch: keyEpoch
        )
        let state = DeviceSyncLocalState(
            groupIdentifier: groupIdentifier,
            deviceIdentifier: pending.proposedDeviceIdentifier,
            deviceCredential: pending.proposedDeviceCredential,
            recoveryCredential: bundle.recoveryCredential,
            keyEpoch: keyEpoch,
            previousKeyEpoch: nil
        )
        do {
            try mutationGate.validate(mutation)
            try await credentials.save(bundle: bundle, state: state) {
                try self.mutationGate.validate(mutation)
            }
            try mutationGate.validate(mutation)
            try await credentials.clearPendingJoin(matching: pending.sessionIdentifier)
            try mutationGate.validate(mutation)
            return state
        } catch {
            try? await credentials.clearGroup(matching: state.groupIdentifier)
            try? await credentials.clearPendingJoin(matching: pending.sessionIdentifier)
            await compensateRemoteMembership(
                api: api,
                path: "v1/sync/groups/leave",
                state: state,
                identity: identity
            )
            throw error
        }
    }
}
