import CryptoKit
import Foundation
import LocalAuthentication
import Security

actor UserPresenceSensitiveClipboardVaultKeyProvider:
    SensitiveClipboardVaultKeyProviding,
    SensitiveClipboardVaultSealingKeyProviding,
    SensitiveClipboardVaultAuthenticationClearing {
    private let service = "de.vossmedien.DisplayPilot.sensitive-vault"
    private let legacyAccount = "local-user-presence-key.v1"
    private let privateKeyAccount = "local-opening-private-key.v2"
    private let publicKeyAccount = "local-sealing-public-key.v2"
    private let authenticationSession = SensitiveClipboardVaultAuthenticationSession(
        makeContext: { NativeSensitiveClipboardVaultAuthenticationContext() }
    )

    func authenticatedKey(reason: String) async throws -> SymmetricKey {
        let context = try await context(reason: reason)
        if let data = try keyData(account: legacyAccount, context: context) {
            return try symmetricKey(data)
        }
        var generated = Data(count: 32)
        let status = generated.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw SensitiveClipboardVaultError.keychain(status) }
        return try symmetricKey(addProtected(generated, account: legacyAccount, context: context))
    }

    func sealingPublicKeyDER() async throws -> Data {
        if let existing = try keyData(account: publicKeyAccount, context: nil) {
            _ = try P256.KeyAgreement.PublicKey(derRepresentation: existing)
            return existing
        }
        let privateKey = P256.KeyAgreement.PrivateKey()
        let privateStatus = addProtectedWithoutAuthentication(
            privateKey.rawRepresentation,
            account: privateKeyAccount
        )
        guard privateStatus == errSecSuccess else {
            if privateStatus == errSecDuplicateItem {
                throw SensitiveClipboardVaultError.invalidKey
            }
            throw SensitiveClipboardVaultError.keychain(privateStatus)
        }
        return try addPublicKey(privateKey.publicKey.derRepresentation)
    }

    func authenticatedOpeningPrivateKey(reason: String) async throws -> Data {
        let context = try await context(reason: reason)
        if try keyData(account: privateKeyAccount, context: context) == nil {
            _ = try await sealingPublicKeyDER()
        }
        try Task.checkCancellation()
        guard let data = try keyData(account: privateKeyAccount, context: context) else {
            throw SensitiveClipboardVaultError.invalidKey
        }
        let privateKey = try P256.KeyAgreement.PrivateKey(rawRepresentation: data)
        try ensurePublicKey(privateKey.publicKey.derRepresentation)
        return data
    }

    func clearAuthenticationSession() async {
        await authenticationSession.clear()
    }

    private func context(reason: String) async throws -> LAContext {
        let authorized = try await authenticationSession.context(reason: reason)
        try Task.checkCancellation()
        return authorized.value
    }

    private func symmetricKey(_ data: Data) throws -> SymmetricKey {
        guard data.count == 32 else { throw SensitiveClipboardVaultError.invalidKey }
        return SymmetricKey(data: data)
    }

    private func keyData(account: String, context: LAContext?) throws -> Data? {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        if let context { query[kSecUseAuthenticationContext] = context }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw SensitiveClipboardVaultError.keychain(status)
        }
        return data
    }

    private func addProtected(_ data: Data, account: String, context: LAContext) throws -> Data {
        let status = addProtectedData(data, account: account, context: context)
        if status == errSecDuplicateItem,
           let existing = try keyData(account: account, context: context) {
            return existing
        }
        guard status == errSecSuccess else { throw SensitiveClipboardVaultError.keychain(status) }
        return data
    }

    private func addProtectedWithoutAuthentication(_ data: Data, account: String) -> OSStatus {
        addProtectedData(data, account: account, context: nil)
    }

    private func addProtectedData(_ data: Data, account: String, context: LAContext?) -> OSStatus {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .userPresence,
            &error
        ) else { return errSecParam }
        var item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrAccessControl: access,
            kSecValueData: data,
            kSecAttrSynchronizable: false
        ]
        if let context {
            item[kSecUseAuthenticationContext] = context
        } else {
            let noninteractiveContext = LAContext()
            noninteractiveContext.interactionNotAllowed = true
            item[kSecUseAuthenticationContext] = noninteractiveContext
        }
        return SecItemAdd(item as CFDictionary, nil)
    }

    private func addPublicKey(_ data: Data) throws -> Data {
        let item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: publicKeyAccount,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData: data,
            kSecAttrSynchronizable: false
        ]
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem,
           let existing = try keyData(account: publicKeyAccount, context: nil) {
            return existing
        }
        guard status == errSecSuccess else { throw SensitiveClipboardVaultError.keychain(status) }
        return data
    }

    private func ensurePublicKey(_ data: Data) throws {
        if let existing = try keyData(account: publicKeyAccount, context: nil) {
            guard existing == data else { throw SensitiveClipboardVaultError.invalidKey }
            return
        }
        _ = try addPublicKey(data)
    }
}
