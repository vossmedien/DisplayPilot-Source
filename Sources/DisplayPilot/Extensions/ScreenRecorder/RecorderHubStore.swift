import AppKit
import CryptoKit
import Foundation
import LicenseCore
import RecorderCore
import RecorderHub
import Security
import UniformTypeIdentifiers

private enum RecorderHubKeychainError: LocalizedError {
    case invalidRecord
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidRecord:
            L10n.string("recorder.hub.keychainInvalid", "Die gespeicherte Hub-Kopplung ist ungültig und muss erneuert werden.")
        case .keychain:
            L10n.string("recorder.hub.keychainFailed", "Die Hub-Kopplung konnte nicht sicher in der Keychain verarbeitet werden.")
        }
    }
}

enum RecorderHubCredentialRecordCodec {
    private struct CurrentRecord: Codable {
        var schemaVersion: Int
        var token: String
    }

    private struct LegacyLeasedRecord: Codable {
        var schemaVersion: Int?
        var token: String
        var issuedAt: Date
        var expiresAt: Date
    }

    static func encode(_ credential: HubDeviceCredential) throws -> Data {
        let record = credential.token.withUnsafeSecretValue {
            CurrentRecord(schemaVersion: 2, token: $0)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(record)
    }

    static func decode(_ data: Data) throws -> HubDeviceCredential {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw RecorderHubKeychainError.invalidRecord
        }
        if object.keys.contains("schemaVersion") {
            guard let schemaVersion = object["schemaVersion"] as? Int else {
                throw RecorderHubKeychainError.invalidRecord
            }
            if schemaVersion == 2,
               let current = try? JSONDecoder().decode(CurrentRecord.self, from: data),
               let token = try? HubDeviceToken(current.token) {
                return HubDeviceCredential(token: token)
            }
            guard schemaVersion == 1 else {
                throw RecorderHubKeychainError.invalidRecord
            }
        }
        // Candidate builds before the durable-token contract stored an
        // artificial local expiry. Preserve the still server-valid token even
        // when that timestamp has passed, while rejecting structurally invalid
        // legacy records.
        let iso8601Decoder = JSONDecoder()
        iso8601Decoder.dateDecodingStrategy = .iso8601
        for decoder in [iso8601Decoder, JSONDecoder()] {
            if let legacy = try? decoder.decode(LegacyLeasedRecord.self, from: data),
               legacy.schemaVersion == nil || legacy.schemaVersion == 1,
               legacy.issuedAt < legacy.expiresAt,
               let token = try? HubDeviceToken(legacy.token) {
                return HubDeviceCredential(token: token)
            }
        }
        throw RecorderHubKeychainError.invalidRecord
    }
}

actor RecorderHubKeychainSecretStore: HubSecretStore {
    private let service: String

    init(service: String = DistributionProfile.current.keychainServiceIdentifier + ".recorder-hub") {
        self.service = service
    }

    func loadDeviceCredential(endpointID: String) async throws -> HubDeviceCredential? {
        var query = baseQuery(endpointID: endpointID)
        query[kSecReturnData] = kCFBooleanTrue
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw RecorderHubKeychainError.keychain(status)
        }
        return try RecorderHubCredentialRecordCodec.decode(data)
    }

    func replaceDeviceCredential(
        _ credential: HubDeviceCredential,
        endpointID: String
    ) async throws {
        let data = try RecorderHubCredentialRecordCodec.encode(credential)
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let update = SecItemUpdate(baseQuery(endpointID: endpointID) as CFDictionary, attributes as CFDictionary)
        if update == errSecItemNotFound {
            var item = baseQuery(endpointID: endpointID)
            attributes.forEach { item[$0.key] = $0.value }
            let add = SecItemAdd(item as CFDictionary, nil)
            guard add == errSecSuccess else { throw RecorderHubKeychainError.keychain(add) }
        } else if update != errSecSuccess {
            throw RecorderHubKeychainError.keychain(update)
        }
    }

    func removeDeviceCredential(endpointID: String) async throws {
        let status = SecItemDelete(baseQuery(endpointID: endpointID) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw RecorderHubKeychainError.keychain(status)
        }
    }

    private func baseQuery(endpointID: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: "device.\(endpointID)",
            kSecAttrSynchronizable: kCFBooleanFalse as Any
        ]
    }
}

enum RecorderHubConnectionState: Equatable, Sendable {
    case disconnected
    case checking
    case ready(version: String, isReady: Bool)
    case pairing
    case paired(version: String, isReady: Bool)
    case pairingRequired(String)
    case failed(String)
}

enum RecorderHubUploadState: Equatable, Sendable {
    case idle
    case selected
    case uploading
    case paused
    case completed(videoID: UUID?)
    case failed(String)

    var isActive: Bool { self == .uploading }
}
