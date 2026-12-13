import Foundation

extension DeviceSyncManager {
    func members() async throws -> [DeviceSyncVisibleMember] {
        let api = try requiredAPI()
        guard let state = try await credentials.localState() else { throw DeviceSyncError.notConfigured }
        let bundle = try await credentials.currentBundle()
        let response: DeviceSyncListMembersResponse = try await api.send(
            path: "v1/sync/devices/list",
            body: DeviceSyncEmptyResponse(ok: true),
            authorization: try await authorization()
        )
        return try response.members.map { member in
            DeviceSyncVisibleMember(
                id: member.id,
                alias: try DeviceSyncPairingCrypto.openAlias(
                    member.encryptedAlias,
                    namingKey: bundle.namingKey,
                    deviceIdentifier: member.id
                ),
                lastSeenAt: member.lastSeenAt,
                appVersion: member.appVersion,
                isLocal: member.id == state.deviceIdentifier,
                agreementPublicKeyDER: member.agreementPublicKeyDER
            )
        }.sorted {
            if $0.isLocal != $1.isLocal { return $0.isLocal }
            return $0.alias.localizedCaseInsensitiveCompare($1.alias) == .orderedAscending
        }
    }

    func renameLocalDevice(_ alias: String) async throws {
        let mutation = try mutationGate.capture()
        let api = try requiredAPI()
        guard let state = try await credentials.localState() else { throw DeviceSyncError.notConfigured }
        let bundle = try await credentials.currentBundle()
        let authorization = try await authorization()
        try mutationGate.validate(mutation)
        let _: DeviceSyncEmptyResponse = try await api.send(
            path: "v1/sync/devices/rename",
            body: DeviceSyncRenameRequest(encryptedAlias: try DeviceSyncPairingCrypto.sealAlias(
                normalizedAlias(alias),
                namingKey: bundle.namingKey,
                deviceIdentifier: state.deviceIdentifier
            )),
            authorization: authorization
        )
    }

    func revokeDevice(_ identifier: String) async throws -> DeviceSyncLocalState {
        let mutation = try mutationGate.capture()
        let api = try requiredAPI()
        guard let state = try await credentials.localState(), identifier != state.deviceIdentifier else {
            throw DeviceSyncError.invalidServerResponse
        }
        let currentMembers = try await members()
        guard currentMembers.contains(where: { $0.id == identifier }) else {
            throw DeviceSyncError.invalidServerResponse
        }
        let nextBundle = try await credentials.makeRotatedBundle()
        let remaining = currentMembers.filter { $0.id != identifier }
        let envelopes = try remaining.map { member in
            DeviceSyncMemberEnvelope(
                deviceIdentifier: member.id,
                envelope: try DeviceSyncPairingCrypto.wrap(
                    bundle: nextBundle,
                    for: member.agreementPublicKeyDER
                )
            )
        }
        let authorization = try await authorization()
        try mutationGate.validate(mutation)
        let _: DeviceSyncEmptyResponse = try await api.send(
            path: "v1/sync/devices/revoke",
            body: DeviceSyncRevokeRequest(
                deviceIdentifier: identifier,
                nextKeyEpoch: nextBundle.keyEpoch,
                nextRecoveryCredentialHash: DeviceSyncRelayAPIClient.sha256(nextBundle.recoveryCredential),
                envelopes: envelopes
            ),
            authorization: authorization
        )
        try mutationGate.validate(mutation)
        try await credentials.commitRotation(nextBundle) {
            try self.mutationGate.validate(mutation)
        }
        try mutationGate.validate(mutation)
        guard let updated = try await credentials.localState() else { throw DeviceSyncError.notConfigured }
        return updated
    }

    func synchronizeKeyEpoch() async throws -> Bool {
        let mutation = try mutationGate.capture()
        let api = try requiredAPI()
        guard let state = try await credentials.localState() else { throw DeviceSyncError.notConfigured }
        let response: DeviceSyncEnvelopeResponse = try await api.send(
            path: "v1/sync/keys/current",
            body: DeviceSyncEmptyResponse(ok: true),
            authorization: try await authorization()
        )
        guard response.keyEpoch != state.keyEpoch else { return false }
        guard response.keyEpoch > state.keyEpoch, let envelope = response.envelope else {
            throw DeviceSyncError.keyEpochUnavailable
        }
        let identity = try await credentials.identity()
        let bundle = try DeviceSyncPairingCrypto.unwrap(
            envelope,
            localAgreementPrivateKey: identity.agreementPrivateKey,
            groupIdentifier: state.groupIdentifier,
            keyEpoch: response.keyEpoch
        )
        try await credentials.installNewerBundle(bundle) {
            try self.mutationGate.validate(mutation)
        }
        return true
    }

    func leaveGroup() async throws -> ClipboardSyncScope {
        let mutation = try mutationGate.capture()
        let api = try requiredAPI()
        guard let state = try await credentials.localState() else { throw DeviceSyncError.notConfigured }
        let authorization = try await authorization()
        try mutationGate.validate(mutation)
        let _: DeviceSyncEmptyResponse = try await api.send(
            path: "v1/sync/groups/leave",
            body: DeviceSyncEmptyResponse(ok: true),
            authorization: authorization
        )
        // The relay has committed the leave. Finish the matching local cleanup
        // even if feature/session invalidation raced with the response.
        try await credentials.clearGroup(matching: state.groupIdentifier)
        return state.scope
    }

    func deleteGroup() async throws -> ClipboardSyncScope {
        let mutation = try mutationGate.capture()
        let api = try requiredAPI()
        guard let state = try await credentials.localState() else { throw DeviceSyncError.notConfigured }
        let authorization = try await authorization()
        try mutationGate.validate(mutation)
        let _: DeviceSyncEmptyResponse = try await api.send(
            path: "v1/sync/groups/delete",
            body: DeviceSyncEmptyResponse(ok: true),
            authorization: authorization
        )
        // A committed delete has the same point-of-no-return semantics as leave.
        try await credentials.clearGroup(matching: state.groupIdentifier)
        return state.scope
    }
}
