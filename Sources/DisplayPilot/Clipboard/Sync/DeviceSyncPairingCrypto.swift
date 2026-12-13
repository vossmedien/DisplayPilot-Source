import CryptoKit
import Foundation

enum DeviceSyncPairingCrypto {
    static func sealAlias(_ alias: String, namingKey: Data, deviceIdentifier: String) throws -> Data {
        try seal(
            Data(alias.prefix(80).utf8),
            using: aliasKey(namingKey),
            context: "DisplayPilot.DeviceAlias.v1|\(deviceIdentifier.lowercased())"
        )
    }

    static func openAlias(_ data: Data, namingKey: Data, deviceIdentifier: String) throws -> String {
        let plaintext = try open(
            data,
            using: aliasKey(namingKey),
            context: "DisplayPilot.DeviceAlias.v1|\(deviceIdentifier.lowercased())"
        )
        guard let value = String(data: plaintext, encoding: .utf8), !value.isEmpty else {
            throw DeviceSyncError.invalidServerResponse
        }
        return value
    }

    static func pairKey(
        localAgreementPrivateKey: Data,
        remoteAgreementPublicKeyDER: Data,
        pairingSecret: Data,
        sessionIdentifier: String
    ) throws -> SymmetricKey {
        let local = try P256.KeyAgreement.PrivateKey(rawRepresentation: localAgreementPrivateKey)
        let remote = try P256.KeyAgreement.PublicKey(derRepresentation: remoteAgreementPublicKeyDER)
        let secret = try local.sharedSecretFromKeyAgreement(with: remote)
        return secret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: pairingSecret,
            sharedInfo: Data("DisplayPilot.Pairing.v1|\(sessionIdentifier.lowercased())".utf8),
            outputByteCount: 32
        )
    }

    static func seal(_ plaintext: Data, using key: SymmetricKey, context: String) throws -> Data {
        let sealed = try AES.GCM.seal(plaintext, using: key, authenticating: Data(context.utf8))
        guard let combined = sealed.combined else { throw DeviceSyncError.pairingProofInvalid }
        return combined
    }

    static func open(_ ciphertext: Data, using key: SymmetricKey, context: String) throws -> Data {
        do {
            return try AES.GCM.open(
                AES.GCM.SealedBox(combined: ciphertext),
                using: key,
                authenticating: Data(context.utf8)
            )
        } catch {
            throw DeviceSyncError.pairingProofInvalid
        }
    }

    static func proof(
        using key: SymmetricKey,
        sessionIdentifier: String,
        deviceIdentifier: String,
        signingPublicKeyDER: Data,
        agreementPublicKeyDER: Data,
        encryptedAlias: Data
    ) -> Data {
        var data = Data("DisplayPilot.Pairing.Proof.v1\n\(sessionIdentifier)\n\(deviceIdentifier)\n".utf8)
        data.append(signingPublicKeyDER)
        data.append(agreementPublicKeyDER)
        data.append(encryptedAlias)
        return Data(HMAC<SHA256>.authenticationCode(for: data, using: key))
    }

    static func safetyFingerprint(using key: SymmetricKey) -> String {
        let value = Data(HMAC<SHA256>.authenticationCode(
            for: Data("DisplayPilot.Pairing.Safety.v1".utf8),
            using: key
        ).prefix(8))
        return stride(from: 0, to: value.count, by: 2).map { offset in
            value[offset..<min(offset + 2, value.count)].map { String(format: "%02X", $0) }.joined()
        }.joined(separator: " ")
    }

    static func wrap(
        bundle: DeviceSyncKeyBundle,
        for agreementPublicKeyDER: Data
    ) throws -> DeviceSyncKeyEnvelope {
        let recipient = try P256.KeyAgreement.PublicKey(derRepresentation: agreementPublicKeyDER)
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: recipient)
        let key = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(bundle.groupIdentifier.utf8),
            sharedInfo: Data("DisplayPilot.KeyEnvelope.v1|\(bundle.keyEpoch)".utf8),
            outputByteCount: 32
        )
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return DeviceSyncKeyEnvelope(
            ephemeralPublicKeyDER: ephemeral.publicKey.derRepresentation,
            ciphertext: try seal(
                try encoder.encode(bundle),
                using: key,
                context: "DisplayPilot.KeyEnvelope.v1|\(bundle.groupIdentifier)|\(bundle.keyEpoch)"
            )
        )
    }

    static func unwrap(
        _ envelope: DeviceSyncKeyEnvelope,
        localAgreementPrivateKey: Data,
        groupIdentifier: String,
        keyEpoch: Int
    ) throws -> DeviceSyncKeyBundle {
        let local = try P256.KeyAgreement.PrivateKey(rawRepresentation: localAgreementPrivateKey)
        let remote = try P256.KeyAgreement.PublicKey(derRepresentation: envelope.ephemeralPublicKeyDER)
        let shared = try local.sharedSecretFromKeyAgreement(with: remote)
        let key = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data(groupIdentifier.utf8),
            sharedInfo: Data("DisplayPilot.KeyEnvelope.v1|\(keyEpoch)".utf8),
            outputByteCount: 32
        )
        let data = try open(
            envelope.ciphertext,
            using: key,
            context: "DisplayPilot.KeyEnvelope.v1|\(groupIdentifier)|\(keyEpoch)"
        )
        let bundle = try PropertyListDecoder().decode(DeviceSyncKeyBundle.self, from: data)
        guard bundle.groupIdentifier == groupIdentifier, bundle.keyEpoch == keyEpoch else {
            throw DeviceSyncError.pairingProofInvalid
        }
        return bundle
    }

    private static func aliasKey(_ namingKey: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: namingKey),
            salt: Data("DisplayPilot.DeviceAlias.v1".utf8),
            info: Data(),
            outputByteCount: 32
        )
    }
}
