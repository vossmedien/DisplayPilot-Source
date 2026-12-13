import CryptoKit
import Foundation
import LocalAuthentication
import Security

protocol ExtensionDataCryptographic: Sendable {
    func seal(_ plaintext: Data, authenticatedContext: Data) async throws -> Data
    func open(_ envelope: Data, authenticatedContext: Data) async throws -> Data
    func clearCachedKey() async
}

protocol ExtensionDataKeyStoring: Sendable {
    func masterKeyData() async throws -> Data?
    func setMasterKeyData(_ data: Data) async throws
}

struct KeychainExtensionDataKeyStore: ExtensionDataKeyStoring {
    private let service = "de.vossmedien.DisplayPilot.extension-data-keys"
    private let account = "extensions.local-master.v1"

    func masterKeyData() async throws -> Data? {
        let service = service
        let account = account
        return try await KeychainOperationExecutor.extensionData.perform {
            var query = Self.query(service: service, account: account)
            query[kSecReturnData] = kCFBooleanTrue
            query[kSecMatchLimit] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = result as? Data else {
                throw ExtensionDataCryptoError.keychain(status)
            }
            return data
        }
    }

    func setMasterKeyData(_ data: Data) async throws {
        let service = service
        let account = account
        try await KeychainOperationExecutor.extensionData.perform {
            let query = Self.query(service: service, account: account)
            let attributes: [CFString: Any] = [
                kSecValueData: data,
                kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
            let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if updateStatus == errSecSuccess { return }
            guard updateStatus == errSecItemNotFound else {
                throw ExtensionDataCryptoError.keychain(updateStatus)
            }
            var item = Self.baseQuery(service: service, account: account)
            attributes.forEach { item[$0.key] = $0.value }
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw ExtensionDataCryptoError.keychain(addStatus)
            }
        }
    }

    private static func baseQuery(service: String, account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrSynchronizable: kCFBooleanFalse as Any
        ]
    }

    private static func query(service: String, account: String) -> [CFString: Any] {
        var result = baseQuery(service: service, account: account)
        let context = LAContext()
        context.interactionNotAllowed = true
        result[kSecUseAuthenticationContext] = context
        return result
    }
}

final class VolatileExtensionDataKeyStore: ExtensionDataKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var value: Data?

    init(value: Data? = nil) {
        self.value = value
    }

    func masterKeyData() async throws -> Data? {
        lock.withLock { value }
    }

    func setMasterKeyData(_ data: Data) async throws {
        lock.withLock { value = data }
    }
}

actor ExtensionDataCryptoService: ExtensionDataCryptographic {
    private struct Envelope: Codable {
        let version: Int
        let combinedCiphertext: Data
    }

    private let keyStore: any ExtensionDataKeyStoring
    private let encoder = PropertyListEncoder()
    private let decoder = PropertyListDecoder()
    private var cachedEncryptionKey: SymmetricKey?

    init(keyStore: any ExtensionDataKeyStoring = KeychainExtensionDataKeyStore()) {
        self.keyStore = keyStore
        encoder.outputFormat = .binary
    }

    func seal(_ plaintext: Data, authenticatedContext: Data) async throws -> Data {
        let box = try AES.GCM.seal(plaintext, using: try await encryptionKey(), authenticating: authenticatedContext)
        guard let combined = box.combined else { throw ExtensionDataCryptoError.invalidEnvelope }
        return try encoder.encode(Envelope(version: 1, combinedCiphertext: combined))
    }

    func open(_ envelope: Data, authenticatedContext: Data) async throws -> Data {
        let decoded = try decoder.decode(Envelope.self, from: envelope)
        guard decoded.version == 1 else { throw ExtensionDataCryptoError.unsupportedVersion(decoded.version) }
        let box = try AES.GCM.SealedBox(combined: decoded.combinedCiphertext)
        return try AES.GCM.open(box, using: try await encryptionKey(), authenticating: authenticatedContext)
    }

    func clearCachedKey() {
        cachedEncryptionKey = nil
    }

    private func encryptionKey() async throws -> SymmetricKey {
        if let cachedEncryptionKey { return cachedEncryptionKey }
        let masterData: Data
        if let stored = try await keyStore.masterKeyData() {
            guard stored.count == 32 else { throw ExtensionDataCryptoError.invalidKey }
            masterData = stored
        } else {
            var generated = Data(count: 32)
            let status = generated.withUnsafeMutableBytes { buffer in
                SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
            }
            guard status == errSecSuccess else { throw ExtensionDataCryptoError.randomGeneration(status) }
            try await keyStore.setMasterKeyData(generated)
            masterData = generated
        }
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: masterData),
            salt: Data("DisplayPilot.Extensions.v1".utf8),
            info: Data("records".utf8),
            outputByteCount: 32
        )
        cachedEncryptionKey = derived
        return derived
    }
}

enum ExtensionDataCryptoError: LocalizedError {
    case keychain(OSStatus)
    case randomGeneration(OSStatus)
    case invalidKey
    case invalidEnvelope
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .keychain(let status):
            L10n.format("extension.storage.error.keychain", "Erweiterungs-Keychain-Zugriff fehlgeschlagen (OSStatus %d).", status)
        case .randomGeneration(let status):
            L10n.format("extension.storage.error.random", "Erweiterungsschlüssel konnte nicht erzeugt werden (OSStatus %d).", status)
        case .invalidKey:
            L10n.string("extension.storage.error.invalidKey", "Der Erweiterungsschlüssel ist ungültig.")
        case .invalidEnvelope:
            L10n.string("extension.storage.error.invalidEnvelope", "Der verschlüsselte Erweiterungsdatensatz ist ungültig.")
        case .unsupportedVersion(let version):
            L10n.format("extension.storage.error.unsupportedVersion", "Erweiterungs-Verschlüsselungsversion %d wird nicht unterstützt.", version)
        }
    }
}
