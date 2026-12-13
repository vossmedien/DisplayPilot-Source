import Foundation

/// Device-local permissions. These are never included in clipboard sync payloads.
struct ClipboardAgentSettings: Codable, Equatable, Sendable {
    var historyItemIDs: Set<String> = []
    var historyCollectionIDs: Set<String> = []
    var isVaultEnabled = false
    var vaultGrants: [String: ClipboardAgentVaultGrant] = [:]

    func permits(_ item: ClipboardItem) -> Bool {
        historyItemIDs.contains(item.id) || !item.collectionIDs.isDisjoint(with: historyCollectionIDs)
    }
}

struct ClipboardAgentVaultGrant: Codable, Equatable, Sendable {
    var allowsReading = false
    var credentialURL: String?

    var isEnabled: Bool { allowsReading || credentialURL != nil }

    static func validatedURL(_ value: String) -> URL? {
        guard value.utf8.count <= 2_048,
              let parts = URLComponents(string: value), parts.scheme == "https",
              let host = parts.host, !host.isEmpty, !host.contains(":"),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port == nil || parts.port == 443,
              host != "localhost", !host.hasSuffix(".localhost"), !host.hasSuffix(".local"),
              !host.allSatisfy({ $0.isNumber || $0 == "." }),
              let url = parts.url else { return nil }
        return url
    }
}
