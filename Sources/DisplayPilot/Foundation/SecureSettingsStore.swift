import Foundation
import Security

enum SecureSettingKey: String, Sendable {
    case webOSHost = "input.webos.host"
    case webOSClientKey = "input.webos.client-key"
    case webOSMACAddress = "input.webos.mac-address"
    case webOSTrustBindings = "input.webos.trust-bindings"
    case pasteMCPConnection = "migration.paste.mcp-connection"
    case commercialInstallationID = "commercial.installation-id"
    case commercialEntitlementToken = "commercial.entitlement-token"
    case commercialProductReceiptV2 = "commercial.product-receipt-v2"
    case commercialLicenseKey = "commercial.license-key"
    case commercialTrustedTimeAnchor = "commercial.trusted-time-anchor"
    case commercialLastIssuedAt = "commercial.last-issued-at"
    case commercialReceiptHighWaterV2 = "commercial.receipt-high-water-v2"
    case commercialHighestAuthorizedBuild = "commercial.highest-authorized-build"
}

protocol SecureSettingsStoring: Sendable {
    func string(for key: SecureSettingKey) throws -> String?
    func setString(_ value: String, for key: SecureSettingKey) throws
    func removeValue(for key: SecureSettingKey) throws
}

struct KeychainSecureSettingsStore: SecureSettingsStoring {
    private let service: String

    init(service: String = DistributionProfile.current.keychainServiceIdentifier) {
        self.service = service
    }

    func string(for key: SecureSettingKey) throws -> String? {
        try KeychainAccessPolicy.checkAccess()
        var query = baseQuery(for: key)
        query[kSecReturnData] = kCFBooleanTrue
        query[kSecMatchLimit] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw SecureSettingsStoreError.keychain(status)
        }
        guard let data = result as? Data,
              let value = String(data: data, encoding: .utf8)
        else {
            throw SecureSettingsStoreError.invalidStoredValue
        }
        return value
    }

    func setString(_ value: String, for key: SecureSettingKey) throws {
        try KeychainAccessPolicy.checkAccess()
        let data = Data(value.utf8)
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(
            baseQuery(for: key) as CFDictionary,
            attributes as CFDictionary
        )

        if updateStatus == errSecItemNotFound {
            var item = baseQuery(for: key)
            attributes.forEach { item[$0.key] = $0.value }
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw SecureSettingsStoreError.keychain(addStatus)
            }
            return
        }

        guard updateStatus == errSecSuccess else {
            throw SecureSettingsStoreError.keychain(updateStatus)
        }
    }

    func removeValue(for key: SecureSettingKey) throws {
        try KeychainAccessPolicy.checkAccess()
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecureSettingsStoreError.keychain(status)
        }
    }

    private func baseQuery(for key: SecureSettingKey) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key.rawValue,
            kSecAttrSynchronizable: kCFBooleanFalse as Any
        ]
    }
}

final class VolatileSecureSettingsStore: SecureSettingsStoring, @unchecked Sendable {
    private var values: [SecureSettingKey: String] = [:]
    private let lock = NSLock()

    func string(for key: SecureSettingKey) throws -> String? {
        lock.withLock { values[key] }
    }

    func setString(_ value: String, for key: SecureSettingKey) throws {
        lock.withLock { values[key] = value }
    }

    func removeValue(for key: SecureSettingKey) throws {
        _ = lock.withLock { values.removeValue(forKey: key) }
    }
}

enum SecureSettingsStoreFactory {
    static func makeDefault(profile: DistributionProfile = .current) -> any SecureSettingsStoring {
        if Bundle.main.bundleURL.pathExtension.lowercased() == "app",
           Bundle.main.bundleIdentifier == profile.bundleIdentifier {
            return KeychainSecureSettingsStore(service: profile.keychainServiceIdentifier)
        }
        return VolatileSecureSettingsStore()
    }
}

enum SecureSettingsStoreError: LocalizedError {
    case keychain(OSStatus)
    case invalidStoredValue

    var errorDescription: String? {
        switch self {
        case .keychain(let status):
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
            return "Keychain-Zugriff fehlgeschlagen: \(detail)"
        case .invalidStoredValue:
            return "Der gespeicherte Keychain-Wert ist ungültig."
        }
    }
}
