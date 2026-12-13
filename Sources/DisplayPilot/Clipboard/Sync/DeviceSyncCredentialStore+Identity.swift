import CryptoKit
import Foundation

extension DeviceSyncCredentialStore {
    func identity() async throws -> DeviceSyncIdentity {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try Task.checkCancellation()
        return try await identityAssumingMutationLock()
    }

    func identityAssumingMutationLock() async throws -> DeviceSyncIdentity {
        let signingData = try await loadOrCreatePrivateKey(
            identifier: .deviceSyncSigningIdentity,
            create: { P256.Signing.PrivateKey().rawRepresentation }
        )
        let agreementData = try await loadOrCreatePrivateKey(
            identifier: .deviceSyncAgreementIdentity,
            create: { P256.KeyAgreement.PrivateKey().rawRepresentation }
        )
        let signing = try P256.Signing.PrivateKey(rawRepresentation: signingData)
        let agreement = try P256.KeyAgreement.PrivateKey(rawRepresentation: agreementData)
        return DeviceSyncIdentity(
            signingPrivateKey: signingData,
            agreementPrivateKey: agreementData,
            signingPublicKeyDER: signing.publicKey.derRepresentation,
            agreementPublicKeyDER: agreement.publicKey.derRepresentation
        )
    }

    private func loadOrCreatePrivateKey(
        identifier: ClipboardKeyIdentifier,
        create: () -> Data
    ) async throws -> Data {
        if let data = try await keyStore.data(for: identifier) { return data }
        let data = create()
        try await keyStore.setData(data, for: identifier)
        return data
    }
}
