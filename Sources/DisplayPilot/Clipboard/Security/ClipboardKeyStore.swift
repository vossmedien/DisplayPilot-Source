import Foundation
import Security

enum ClipboardKeyIdentifier: String, Sendable {
    case localMaster = "clipboard.local-master.v1"
    case syncMaster = "clipboard.sync-master.v1"
    case deviceSyncMaster = "clipboard.device-sync-master.v1"
    case deviceSyncPreviousMaster = "clipboard.device-sync-previous-master.v1"
    case deviceSyncNamingKey = "clipboard.device-sync-naming-key.v1"
    case deviceSyncSigningIdentity = "clipboard.device-sync-signing.v1"
    case deviceSyncAgreementIdentity = "clipboard.device-sync-agreement.v1"
    case deviceSyncState = "clipboard.device-sync-state.v1"
    case deviceSyncActivation = "clipboard.device-sync-activation.v1"
    case deviceSyncPendingJoin = "clipboard.device-sync-pending-join.v1"
    case deviceSyncPendingInvite = "clipboard.device-sync-pending-invite.v1"
}

protocol ClipboardKeyStoring: Sendable {
    func data(for identifier: ClipboardKeyIdentifier) async throws -> Data?
    func setData(_ data: Data, for identifier: ClipboardKeyIdentifier) async throws
    func removeData(for identifier: ClipboardKeyIdentifier) async throws
}

struct KeychainClipboardKeyStore: ClipboardKeyStoring {
    let service: String

    init(service: String = "de.vossmedien.DisplayPilot.clipboard-keys") {
        self.service = service
    }
}

final class VolatileClipboardKeyStore: ClipboardKeyStoring, @unchecked Sendable {
    private var values: [ClipboardKeyIdentifier: Data]
    private let lock = NSLock()

    init(values: [ClipboardKeyIdentifier: Data] = [:]) {
        self.values = values
    }

    func data(for identifier: ClipboardKeyIdentifier) async throws -> Data? {
        lock.withLock { values[identifier] }
    }

    func setData(_ data: Data, for identifier: ClipboardKeyIdentifier) async throws {
        lock.withLock { values[identifier] = data }
    }

    func removeData(for identifier: ClipboardKeyIdentifier) async throws {
        _ = lock.withLock { values.removeValue(forKey: identifier) }
    }
}

enum ClipboardKeyStoreError: LocalizedError {
    case keychain(OSStatus)
    case randomGeneration(OSStatus)
    case invalidKeyLength

    var errorDescription: String? {
        switch self {
        case .keychain(let status): return "Clipboard-Keychain-Zugriff fehlgeschlagen (OSStatus \(status))."
        case .randomGeneration(let status): return "Clipboard-Schlüssel konnte nicht erzeugt werden (OSStatus \(status))."
        case .invalidKeyLength: return "Der Clipboard-Schlüssel hat eine ungültige Länge."
        }
    }
}
