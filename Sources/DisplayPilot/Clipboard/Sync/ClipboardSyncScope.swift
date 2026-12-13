import Foundation

enum ClipboardSyncProvider: String, Codable, CaseIterable, Sendable {
    case disabled
    case iCloud
    case displayPilotDevices

    var isEnabled: Bool { self != .disabled }
}

struct ClipboardSyncScope: Codable, Equatable, Hashable, Sendable {
    static let iCloudPrivate = ClipboardSyncScope(provider: .iCloud, identifier: "private")
    static let iCloudPrivateVault = ClipboardSyncScope(provider: .iCloud, identifier: "private-vault")

    let provider: ClipboardSyncProvider
    let identifier: String

    init(provider: ClipboardSyncProvider, identifier: String) {
        self.provider = provider
        self.identifier = identifier
    }

    static func displayPilot(groupIdentifier: String) -> ClipboardSyncScope {
        ClipboardSyncScope(provider: .displayPilotDevices, identifier: groupIdentifier.lowercased())
    }

    static func displayPilotVault(groupIdentifier: String) -> ClipboardSyncScope {
        ClipboardSyncScope(provider: .displayPilotDevices, identifier: "\(groupIdentifier.lowercased())-vault")
    }

    var isProtectedVault: Bool {
        self == .iCloudPrivateVault || (provider == .displayPilotDevices && identifier.hasSuffix("-vault"))
    }

    var storageIdentifier: String { "\(provider.rawValue):\(identifier)" }

    init?(storageIdentifier: String) {
        guard let separator = storageIdentifier.firstIndex(of: ":"),
              let provider = ClipboardSyncProvider(rawValue: String(storageIdentifier[..<separator]))
        else { return nil }
        let identifier = String(storageIdentifier[storageIdentifier.index(after: separator)...])
        guard !identifier.isEmpty else { return nil }
        self.init(provider: provider, identifier: identifier)
    }
}

enum ClipboardSyncProviderSelectionError: LocalizedError, Equatable {
    case disabled
    case deviceGroupMissing

    var errorDescription: String? {
        switch self {
        case .disabled:
            L10n.string("clipboard.sync.error.disabled", "Der Sync ist deaktiviert.")
        case .deviceGroupMissing:
            L10n.string(
                "clipboard.sync.error.deviceGroupMissing",
                "Richte zuerst eine DisplayPilot-Sync-Gruppe ein oder verbinde diesen Mac mit einem Gerät."
            )
        }
    }
}
