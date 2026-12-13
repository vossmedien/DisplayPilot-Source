import Foundation

struct DeviceSyncLocalState: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version = currentVersion
    var groupIdentifier: String
    var deviceIdentifier: String
    var deviceCredential: String
    var recoveryCredential: String
    var keyEpoch: Int
    var previousKeyEpoch: Int?

    var scope: ClipboardSyncScope { .displayPilot(groupIdentifier: groupIdentifier) }
}

struct DeviceSyncKeyBundle: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version = currentVersion
    var groupIdentifier: String
    var namingKey: Data
    var encryptionKey: Data
    var keyEpoch: Int
    var recoveryCredential: String
}

struct DeviceSyncPendingJoin: Codable, Equatable, Sendable {
    var sessionIdentifier: String
    var pairingSecret: Data
    var joinReceipt: String
    var proposedDeviceIdentifier: String
    var proposedDeviceCredential: String
    var inviterAgreementPublicKey: Data
    var expiresAt: Date
}

struct DeviceSyncPendingInvite: Codable, Equatable, Sendable {
    var sessionIdentifier: String
    var pairingSecret: Data
    var expiresAt: Date
}

struct DeviceSyncIdentity: Equatable, Sendable {
    var signingPrivateKey: Data
    var agreementPrivateKey: Data
    var signingPublicKeyDER: Data
    var agreementPublicKeyDER: Data
}

struct DeviceSyncPairingCode: Equatable, Sendable {
    static let prefix = "DPP1"

    var sessionIdentifier: String
    var secret: Data

    var encoded: String {
        "\(Self.prefix).\(sessionIdentifier).\(secret.base64URLEncodedString())"
    }

    init(sessionIdentifier: String, secret: Data) {
        self.sessionIdentifier = sessionIdentifier.lowercased()
        self.secret = secret
    }

    init?(encoded: String) {
        let components = encoded.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard components.count == 3,
              components[0] == Substring(Self.prefix),
              UUID(uuidString: String(components[1])) != nil,
              let secret = Data(base64URL: String(components[2])),
              secret.count >= 16
        else { return nil }
        self.init(sessionIdentifier: String(components[1]), secret: secret)
    }
}

struct DeviceSyncMember: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var encryptedAlias: Data
    var signingPublicKeyDER: Data
    var agreementPublicKeyDER: Data
    var lastSeenAt: Date
    var appVersion: String
    var isLocal: Bool = false
}

struct DeviceSyncVisibleMember: Equatable, Identifiable, Sendable {
    var id: String
    var alias: String
    var lastSeenAt: Date
    var appVersion: String
    var isLocal: Bool
    var agreementPublicKeyDER: Data
}

struct DeviceSyncPairingRequest: Codable, Equatable, Sendable {
    var sessionIdentifier: String
    var proposedDeviceIdentifier: String
    var signingPublicKeyDER: Data
    var agreementPublicKeyDER: Data
    var encryptedAlias: Data
    var proof: Data
    var safetyFingerprint: String
}

struct DeviceSyncPairingInvitation: Equatable, Sendable {
    var code: DeviceSyncPairingCode
    var expiresAt: Date
}

struct DeviceSyncJoinPreview: Equatable, Sendable {
    var safetyFingerprint: String
    var expiresAt: Date
}

struct DeviceSyncIncomingPairing: Equatable, Sendable {
    var request: DeviceSyncPairingRequest
    var deviceAlias: String
    var safetyFingerprint: String
    var expiresAt: Date
}

struct DeviceSyncKeyEnvelope: Codable, Equatable, Sendable {
    var ephemeralPublicKeyDER: Data
    var ciphertext: Data
}

extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL: String) {
        var value = base64URL.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        value += String(repeating: "=", count: (4 - value.count % 4) % 4)
        self.init(base64Encoded: value)
    }
}
