import CryptoKit
import Foundation

enum WebOSTrustBindingState: String, Codable, Sendable {
    case unconfigured
    case bound
    case invalidHost
    case unavailable
}

enum WebOSTrustDecision: Equatable, Sendable {
    case trustedFirstUse
    case trustedExisting
    case certificateChanged
}

protocol WebOSTrustStoring: Sendable {
    func evaluate(host: String, certificateData: Data) throws -> WebOSTrustDecision
    func state(for host: String) throws -> WebOSTrustBindingState
    func reset(host: String) throws
}

final class SecureWebOSTrustStore: WebOSTrustStoring, @unchecked Sendable {
    private struct Registry: Codable {
        var fingerprintsByHostKey: [String: String] = [:]
    }

    private let secureStore: any SecureSettingsStoring
    private let lock = NSLock()

    init(secureStore: any SecureSettingsStoring = SecureSettingsStoreFactory.makeDefault()) {
        self.secureStore = secureStore
    }

    func evaluate(host: String, certificateData: Data) throws -> WebOSTrustDecision {
        guard WebOSTrustPolicy.isAllowedLocalHost(host) else {
            throw WebOSTrustStoreError.invalidHost
        }

        return try lock.withLock {
            var registry = try loadRegistry()
            let hostKey = WebOSTrustPolicy.hostKey(for: host)
            let fingerprint = WebOSTrustPolicy.fingerprint(for: certificateData)
            if let savedFingerprint = registry.fingerprintsByHostKey[hostKey] {
                return savedFingerprint == fingerprint ? .trustedExisting : .certificateChanged
            }

            registry.fingerprintsByHostKey[hostKey] = fingerprint
            try saveRegistry(registry)
            return .trustedFirstUse
        }
    }

    func state(for host: String) throws -> WebOSTrustBindingState {
        guard WebOSTrustPolicy.isAllowedLocalHost(host) else {
            return host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .unconfigured : .invalidHost
        }
        return try lock.withLock {
            try loadRegistry().fingerprintsByHostKey[WebOSTrustPolicy.hostKey(for: host)] == nil
                ? .unconfigured
                : .bound
        }
    }

    func reset(host: String) throws {
        guard WebOSTrustPolicy.isAllowedLocalHost(host) else {
            throw WebOSTrustStoreError.invalidHost
        }
        try lock.withLock {
            var registry = try loadRegistry()
            registry.fingerprintsByHostKey.removeValue(forKey: WebOSTrustPolicy.hostKey(for: host))
            try saveRegistry(registry)
        }
    }

    private func loadRegistry() throws -> Registry {
        guard let encoded = try secureStore.string(for: .webOSTrustBindings),
              !encoded.isEmpty
        else {
            return Registry()
        }
        guard let data = encoded.data(using: .utf8) else {
            throw WebOSTrustStoreError.invalidRegistry
        }
        do {
            return try JSONDecoder().decode(Registry.self, from: data)
        } catch {
            throw WebOSTrustStoreError.invalidRegistry
        }
    }

    private func saveRegistry(_ registry: Registry) throws {
        if registry.fingerprintsByHostKey.isEmpty {
            try secureStore.removeValue(for: .webOSTrustBindings)
            return
        }
        let data = try JSONEncoder().encode(registry)
        try secureStore.setString(String(decoding: data, as: UTF8.self), for: .webOSTrustBindings)
    }
}

enum WebOSTrustPolicy {
    static func isAllowedLocalHost(_ host: String) -> Bool {
        let host = normalizedHost(host)
        guard !host.isEmpty else {
            return false
        }
        if host.hasSuffix(".local") {
            return true
        }
        if host.contains(":") {
            guard let firstHextet = host.split(separator: ":", omittingEmptySubsequences: false).first,
                  let value = UInt16(firstHextet, radix: 16)
            else {
                return false
            }
            return value & 0xFE00 == 0xFC00 || value & 0xFFC0 == 0xFE80
        }

        let octets = host.split(separator: ".").compactMap { UInt8($0) }
        guard octets.count == 4 else {
            return false
        }
        return octets[0] == 10 ||
            (octets[0] == 172 && (16...31).contains(octets[1])) ||
            (octets[0] == 192 && octets[1] == 168) ||
            (octets[0] == 169 && octets[1] == 254)
    }

    static func normalizedHost(_ host: String) -> String {
        host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
    }

    static func hostKey(for host: String) -> String {
        digest(Data(normalizedHost(host).utf8))
    }

    static func fingerprint(for certificateData: Data) -> String {
        digest(certificateData)
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

enum WebOSTrustStoreError: Error {
    case invalidHost
    case invalidRegistry
}
