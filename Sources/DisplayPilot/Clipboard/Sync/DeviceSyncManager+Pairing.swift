import CryptoKit
import Foundation

extension DeviceSyncManager {
    func startPairing() async throws -> DeviceSyncPairingInvitation {
        let mutation = try mutationGate.capture()
        let api = try requiredAPI()
        let secret = try randomData(count: 32)
        let authorization = try await authorization()
        try mutationGate.validate(mutation)
        let response: DeviceSyncStartPairingResponse = try await api.send(
            path: "v1/sync/pairing/start",
            body: DeviceSyncStartPairingRequest(
                pairingSecretHash: DeviceSyncRelayAPIClient.sha256(secret.base64URLEncodedString())
            ),
            authorization: authorization
        )
        let code = DeviceSyncPairingCode(
            sessionIdentifier: response.sessionIdentifier,
            secret: secret
        )
        try mutationGate.validate(mutation)
        let pendingInvite = DeviceSyncPendingInvite(
            sessionIdentifier: response.sessionIdentifier,
            pairingSecret: secret,
            expiresAt: response.expiresAt
        )
        try await credentials.savePendingInvite(pendingInvite) {
            try self.mutationGate.validate(mutation)
        }
        do {
            try mutationGate.validate(mutation)
        } catch {
            try? await credentials.clearPendingInvite(matching: pendingInvite.sessionIdentifier)
            throw error
        }
        return DeviceSyncPairingInvitation(code: code, expiresAt: response.expiresAt)
    }

    func requestJoin(
        code encodedCode: String,
        alias: String,
        appVersion: String
    ) async throws -> DeviceSyncJoinPreview {
        let mutation = try mutationGate.capture()
        guard let code = DeviceSyncPairingCode(encoded: encodedCode) else {
            throw DeviceSyncError.invalidPairingCode
        }
        let api = try requiredAPI()
        let lookup: DeviceSyncPairingLookupResponse = try await api.send(
            path: "v1/sync/pairing/lookup",
            body: DeviceSyncPairingLookupRequest(
                sessionIdentifier: code.sessionIdentifier,
                pairingSecret: code.secret.base64URLEncodedString()
            ),
            authorization: .none
        )
        guard lookup.expiresAt > Date() else { throw DeviceSyncError.pairingExpired }
        let identity = try await credentials.identity()
        let pairKey = try DeviceSyncPairingCrypto.pairKey(
            localAgreementPrivateKey: identity.agreementPrivateKey,
            remoteAgreementPublicKeyDER: lookup.inviterAgreementPublicKeyDER,
            pairingSecret: code.secret,
            sessionIdentifier: code.sessionIdentifier
        )
        let deviceIdentifier = UUID().uuidString.lowercased()
        let deviceCredential = try randomData(count: 32).base64URLEncodedString()
        let joinReceipt = try randomData(count: 32).base64URLEncodedString()
        let encryptedAlias = try DeviceSyncPairingCrypto.seal(
            Data(normalizedAlias(alias).utf8),
            using: pairKey,
            context: "DisplayPilot.Pairing.Alias.v1|\(code.sessionIdentifier)"
        )
        let fingerprint = DeviceSyncPairingCrypto.safetyFingerprint(using: pairKey)
        let proof = DeviceSyncPairingCrypto.proof(
            using: pairKey,
            sessionIdentifier: code.sessionIdentifier,
            deviceIdentifier: deviceIdentifier,
            signingPublicKeyDER: identity.signingPublicKeyDER,
            agreementPublicKeyDER: identity.agreementPublicKeyDER,
            encryptedAlias: encryptedAlias
        )
        let bootstrapAuthorization = try await bootstrapAuthorization()
        try mutationGate.validate(mutation)
        let _: DeviceSyncEmptyResponse = try await api.send(
            path: "v1/sync/pairing/join",
            body: DeviceSyncJoinPairingRequest(
                sessionIdentifier: code.sessionIdentifier,
                pairingSecret: code.secret.base64URLEncodedString(),
                joinReceiptHash: DeviceSyncRelayAPIClient.sha256(joinReceipt),
                proposedDeviceIdentifier: deviceIdentifier,
                proposedDeviceCredentialHash: DeviceSyncRelayAPIClient.sha256(deviceCredential),
                signingPublicKeyDER: identity.signingPublicKeyDER,
                agreementPublicKeyDER: identity.agreementPublicKeyDER,
                encryptedAlias: encryptedAlias,
                proof: proof,
                safetyFingerprint: fingerprint,
                appVersion: String(appVersion.prefix(40))
            ),
            authorization: bootstrapAuthorization
        )
        try mutationGate.validate(mutation)
        let pendingJoin = DeviceSyncPendingJoin(
            sessionIdentifier: code.sessionIdentifier,
            pairingSecret: code.secret,
            joinReceipt: joinReceipt,
            proposedDeviceIdentifier: deviceIdentifier,
            proposedDeviceCredential: deviceCredential,
            inviterAgreementPublicKey: lookup.inviterAgreementPublicKeyDER,
            expiresAt: lookup.expiresAt
        )
        try await credentials.savePendingJoin(pendingJoin) {
            try self.mutationGate.validate(mutation)
        }
        do {
            try mutationGate.validate(mutation)
        } catch {
            try? await credentials.clearPendingJoin(matching: pendingJoin.sessionIdentifier)
            throw error
        }
        return DeviceSyncJoinPreview(safetyFingerprint: fingerprint, expiresAt: lookup.expiresAt)
    }

    func incomingPairing() async throws -> DeviceSyncIncomingPairing? {
        guard let invite = try await credentials.pendingInvite() else { return nil }
        guard invite.expiresAt > Date() else {
            try await credentials.clearPendingInvite(matching: invite.sessionIdentifier)
            throw DeviceSyncError.pairingExpired
        }
        let api = try requiredAPI()
        let response: DeviceSyncPairingPollResponse = try await api.send(
            path: "v1/sync/pairing/poll",
            body: DeviceSyncPairingPollRequest(sessionIdentifier: invite.sessionIdentifier),
            authorization: try await authorization()
        )
        guard let request = response.request else { return nil }
        let identity = try await credentials.identity()
        let key = try DeviceSyncPairingCrypto.pairKey(
            localAgreementPrivateKey: identity.agreementPrivateKey,
            remoteAgreementPublicKeyDER: request.agreementPublicKeyDER,
            pairingSecret: invite.pairingSecret,
            sessionIdentifier: invite.sessionIdentifier
        )
        let expected = DeviceSyncPairingCrypto.proof(
            using: key,
            sessionIdentifier: request.sessionIdentifier,
            deviceIdentifier: request.proposedDeviceIdentifier,
            signingPublicKeyDER: request.signingPublicKeyDER,
            agreementPublicKeyDER: request.agreementPublicKeyDER,
            encryptedAlias: request.encryptedAlias
        )
        guard expected == request.proof,
              DeviceSyncPairingCrypto.safetyFingerprint(using: key) == request.safetyFingerprint
        else { throw DeviceSyncError.pairingProofInvalid }
        let aliasData = try DeviceSyncPairingCrypto.open(
            request.encryptedAlias,
            using: key,
            context: "DisplayPilot.Pairing.Alias.v1|\(invite.sessionIdentifier)"
        )
        guard let alias = String(data: aliasData, encoding: .utf8), !alias.isEmpty else {
            throw DeviceSyncError.pairingProofInvalid
        }
        return DeviceSyncIncomingPairing(
            request: request,
            deviceAlias: alias,
            safetyFingerprint: request.safetyFingerprint,
            expiresAt: response.expiresAt
        )
    }

    func approvePairing(_ incoming: DeviceSyncIncomingPairing) async throws {
        let mutation = try mutationGate.capture()
        guard let invite = try await credentials.pendingInvite(),
              invite.sessionIdentifier == incoming.request.sessionIdentifier,
              invite.expiresAt > Date()
        else { throw DeviceSyncError.pairingExpired }
        let bundle = try await credentials.currentBundle()
        let envelope = try DeviceSyncPairingCrypto.wrap(
            bundle: bundle,
            for: incoming.request.agreementPublicKeyDER
        )
        // The alias supplied while joining is encrypted with the short-lived
        // pairing key so the inviter can verify it before approval. Store a new
        // envelope under the durable group naming key atomically with approval;
        // otherwise every member-list refresh would try to open pairing-key
        // ciphertext as a group alias and fail its authentication check.
        let encryptedAlias = try DeviceSyncPairingCrypto.sealAlias(
            normalizedAlias(incoming.deviceAlias),
            namingKey: bundle.namingKey,
            deviceIdentifier: incoming.request.proposedDeviceIdentifier
        )
        let api = try requiredAPI()
        let authorization = try await authorization()
        try mutationGate.validate(mutation)
        var approvalMayHaveSucceeded = false
        do {
            approvalMayHaveSucceeded = true
            let _: DeviceSyncEmptyResponse = try await api.send(
                path: "v1/sync/pairing/approve",
                body: DeviceSyncPairingApprovalRequest(
                    sessionIdentifier: invite.sessionIdentifier,
                    proposedDeviceIdentifier: incoming.request.proposedDeviceIdentifier,
                    keyEnvelope: envelope,
                    encryptedAlias: encryptedAlias
                ),
                authorization: authorization
            )
            try mutationGate.validate(mutation)
            try await credentials.clearPendingInvite(matching: invite.sessionIdentifier)
            try mutationGate.validate(mutation)
        } catch {
            try? await credentials.clearPendingInvite(matching: invite.sessionIdentifier)
            if approvalMayHaveSucceeded {
                await compensateApprovedPairing(
                    deviceIdentifier: incoming.request.proposedDeviceIdentifier
                )
            }
            throw error
        }
    }

}
