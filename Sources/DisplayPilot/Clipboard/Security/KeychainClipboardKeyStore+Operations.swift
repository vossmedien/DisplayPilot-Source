import Foundation
import LocalAuthentication
import Security

extension KeychainClipboardKeyStore {
    func data(for identifier: ClipboardKeyIdentifier) async throws -> Data? {
        try KeychainAccessPolicy.checkAccess()
        let service = service
        return try await KeychainOperationExecutor.clipboardKeys.perform {
            try Self.readData(service: service, identifier: identifier)
        }
    }

    func setData(_ data: Data, for identifier: ClipboardKeyIdentifier) async throws {
        try KeychainAccessPolicy.checkAccess()
        let service = service
        try await KeychainOperationExecutor.clipboardKeys.perform {
            try Self.writeData(data, service: service, identifier: identifier)
        }
    }

    func removeData(for identifier: ClipboardKeyIdentifier) async throws {
        try KeychainAccessPolicy.checkAccess()
        let service = service
        try await KeychainOperationExecutor.clipboardKeys.perform {
            try Self.removeData(service: service, identifier: identifier)
        }
    }

    private static func readData(
        service: String,
        identifier: ClipboardKeyIdentifier
    ) throws -> Data? {
        var query = nonInteractiveQuery(
            service: service,
            identifier: identifier,
            synchronizable: identifier == .syncMaster
        )
        query[kSecReturnData] = kCFBooleanTrue
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if identifier == .syncMaster,
           (status == errSecItemNotFound || allowsLocalSyncFallback(status)) {
            return try fallbackSyncData(service: service)
        }
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw ClipboardKeyStoreError.keychain(status)
        }
        return data
    }

    private static func writeData(
        _ data: Data,
        service: String,
        identifier: ClipboardKeyIdentifier
    ) throws {
        if identifier == .syncMaster {
            try setSyncData(data, service: service)
            return
        }
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let query = nonInteractiveQuery(service: service, identifier: identifier)
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecItemNotFound {
            var item = baseQuery(service: service, identifier: identifier, synchronizable: false)
            attributes.forEach { item[$0.key] = $0.value }
            let add = SecItemAdd(item as CFDictionary, nil)
            guard add == errSecSuccess else { throw ClipboardKeyStoreError.keychain(add) }
            return
        }
        guard update == errSecSuccess else { throw ClipboardKeyStoreError.keychain(update) }
    }

    private static func removeData(
        service: String,
        identifier: ClipboardKeyIdentifier
    ) throws {
        let status = SecItemDelete(nonInteractiveQuery(
            service: service,
            identifier: identifier,
            synchronizable: identifier == .syncMaster
        ) as CFDictionary)
        guard status == errSecSuccess
                || status == errSecItemNotFound
                || (identifier == .syncMaster && allowsLocalSyncFallback(status)) else {
            throw ClipboardKeyStoreError.keychain(status)
        }
        if identifier == .syncMaster {
            let fallback = SecItemDelete(nonInteractiveQuery(
                service: service,
                identifier: identifier,
                synchronizable: false
            ) as CFDictionary)
            guard fallback == errSecSuccess || fallback == errSecItemNotFound else {
                throw ClipboardKeyStoreError.keychain(fallback)
            }
        }
    }

    private static func baseQuery(
        service: String,
        identifier: ClipboardKeyIdentifier,
        synchronizable: Bool
    ) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: identifier.rawValue,
            kSecAttrSynchronizable: synchronizable ? kCFBooleanTrue as Any : kCFBooleanFalse as Any
        ]
    }

    private static func nonInteractiveQuery(
        service: String,
        identifier: ClipboardKeyIdentifier,
        synchronizable: Bool = false
    ) -> [CFString: Any] {
        var query = baseQuery(
            service: service,
            identifier: identifier,
            synchronizable: synchronizable
        )
        let context = LAContext()
        context.interactionNotAllowed = true
        query[kSecUseAuthenticationContext] = context
        return query
    }

    private static func fallbackSyncData(service: String) throws -> Data? {
        var query = nonInteractiveQuery(
            service: service,
            identifier: .syncMaster,
            synchronizable: false
        )
        query[kSecReturnData] = kCFBooleanTrue
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw ClipboardKeyStoreError.keychain(status)
        }
        return data
    }

    private static func setSyncData(_ data: Data, service: String) throws {
        let synchronizedQuery = nonInteractiveQuery(
            service: service,
            identifier: .syncMaster,
            synchronizable: true
        )
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock
        ]
        let update = SecItemUpdate(synchronizedQuery as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else {
            if allowsLocalSyncFallback(update) { return try setLocalSyncFallback(data, service: service) }
            throw ClipboardKeyStoreError.keychain(update)
        }
        var item = baseQuery(service: service, identifier: .syncMaster, synchronizable: true)
        attributes.forEach { item[$0.key] = $0.value }
        let add = SecItemAdd(item as CFDictionary, nil)
        if add == errSecSuccess { return }
        if allowsLocalSyncFallback(add) { return try setLocalSyncFallback(data, service: service) }
        throw ClipboardKeyStoreError.keychain(add)
    }

    private static func setLocalSyncFallback(_ data: Data, service: String) throws {
        let query = nonInteractiveQuery(
            service: service,
            identifier: .syncMaster,
            synchronizable: false
        )
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw ClipboardKeyStoreError.keychain(update) }
        var item = baseQuery(service: service, identifier: .syncMaster, synchronizable: false)
        attributes.forEach { item[$0.key] = $0.value }
        let add = SecItemAdd(item as CFDictionary, nil)
        guard add == errSecSuccess else { throw ClipboardKeyStoreError.keychain(add) }
    }

    private static func allowsLocalSyncFallback(_ status: OSStatus) -> Bool {
        status == errSecNotAvailable || status == errSecMissingEntitlement
    }
}
