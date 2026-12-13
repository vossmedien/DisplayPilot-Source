import CryptoKit
import Foundation
import Security

enum ClipboardCryptoPurpose: String, Codable, Sendable {
    case itemPayload
    case blob
    case preview
    case library
    case stack
    case export
    case sync
}

struct ClipboardEncryptionEnvelope: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var combinedCiphertext: Data

    init(version: Int = currentVersion, combinedCiphertext: Data) {
        self.version = version
        self.combinedCiphertext = combinedCiphertext
    }
}

actor ClipboardCryptoService: ClipboardCryptographic {
    private let keyStore: any ClipboardKeyStoring
    private let encoder = PropertyListEncoder()
    private let decoder = PropertyListDecoder()
    private var cachedLocalMasterKey: SymmetricKey?

    init(keyStore: any ClipboardKeyStoring = KeychainClipboardKeyStore()) {
        self.keyStore = keyStore
        encoder.outputFormat = .binary
    }

    func seal(
        _ plaintext: Data,
        purpose: ClipboardCryptoPurpose,
        authenticatedContext: Data
    ) async throws -> Data {
        let key = try await derivedKey(purpose: purpose.rawValue)
        let sealed = try AES.GCM.seal(plaintext, using: key, authenticating: authenticatedContext)
        guard let combined = sealed.combined else { throw ClipboardCryptoError.invalidEnvelope }
        return try encoder.encode(ClipboardEncryptionEnvelope(combinedCiphertext: combined))
    }

    func open(
        _ envelopeData: Data,
        purpose: ClipboardCryptoPurpose,
        authenticatedContext: Data
    ) async throws -> Data {
        let envelope = try decoder.decode(ClipboardEncryptionEnvelope.self, from: envelopeData)
        guard envelope.version == ClipboardEncryptionEnvelope.currentVersion else {
            throw ClipboardCryptoError.unsupportedEnvelope(envelope.version)
        }
        let box = try AES.GCM.SealedBox(combined: envelope.combinedCiphertext)
        return try AES.GCM.open(
            box,
            using: try await derivedKey(purpose: purpose.rawValue),
            authenticating: authenticatedContext
        )
    }

    func blindToken(for value: Data, namespace: String) async throws -> Data {
        let key = try await derivedKey(purpose: "blind-index.\(namespace)")
        return Data(HMAC<SHA256>.authenticationCode(for: value, using: key))
    }

    func eraseLocalKey() async throws {
        cachedLocalMasterKey = nil
        try await keyStore.removeData(for: .localMaster)
    }

    func clearCachedKeys() {
        cachedLocalMasterKey = nil
    }

    private func derivedKey(purpose: String) async throws -> SymmetricKey {
        let master = try await localMasterKey()
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: master,
            salt: Data("DisplayPilot.Clipboard.v1".utf8),
            info: Data(purpose.utf8),
            outputByteCount: 32
        )
    }

    private func localMasterKey() async throws -> SymmetricKey {
        if let cachedLocalMasterKey { return cachedLocalMasterKey }
        if let existing = try await keyStore.data(for: .localMaster) {
            guard existing.count == 32 else { throw ClipboardKeyStoreError.invalidKeyLength }
            let key = SymmetricKey(data: existing)
            cachedLocalMasterKey = key
            return key
        }

        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw ClipboardKeyStoreError.randomGeneration(status) }
        try await keyStore.setData(bytes, for: .localMaster)
        let key = SymmetricKey(data: bytes)
        cachedLocalMasterKey = key
        return key
    }
}

enum ClipboardCryptoError: LocalizedError {
    case invalidEnvelope
    case unsupportedEnvelope(Int)

    var errorDescription: String? {
        switch self {
        case .invalidEnvelope: return "Der verschlüsselte Clipboard-Datensatz ist ungültig."
        case .unsupportedEnvelope(let version): return "Clipboard-Verschlüsselungsversion \(version) wird nicht unterstützt."
        }
    }
}
