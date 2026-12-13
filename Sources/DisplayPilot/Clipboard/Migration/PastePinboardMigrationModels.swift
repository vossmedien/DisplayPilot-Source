import CryptoKit
import Foundation

struct PasteMCPConnection: Codable, Equatable, Sendable {
    var serverURL: URL
    var bearerToken: String

    static func validated(serverURL: String, bearerToken: String) throws -> Self {
        let rawURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawToken = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rawURL.count <= 2_048,
              let url = URL(string: rawURL),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.user == nil,
              components.password == nil,
              Self.isLoopback(components.host),
              !rawToken.isEmpty,
              rawToken.count <= 4_096
        else {
            throw PastePinboardMigrationError.invalidConnection
        }
        let token = rawToken.hasPrefix("Bearer ") ? String(rawToken.dropFirst(7)) : rawToken
        guard !token.isEmpty else { throw PastePinboardMigrationError.invalidConnection }
        return Self(serverURL: url, bearerToken: token)
    }

    private static func isLoopback(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }
}

struct PastePinboardDescriptor: Equatable, Identifiable, Sendable {
    var sourceIdentifier: String?
    var name: String
    var colorHex: String
    var sourceOrder: Int
    var itemCount: Int = 0

    var id: String { sourceIdentifier ?? "name:\(name)" }

    var localCollectionIdentifier: String {
        let source = sourceIdentifier ?? normalizedName
        let digest = SHA256.hash(data: Data(source.utf8))
        let suffix = digest.prefix(16).map { String(format: "%02x", $0) }.joined()
        return "paste-pinboard-\(suffix)"
    }

    var normalizedName: String {
        name.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }
}

struct PastePinboardImportResult: Equatable, Sendable {
    var importedCount: Int
    var updatedCount: Int
    var skippedCount: Int
}

protocol PastePinboardDiscovering: Sendable {
    func pinboards(using connection: PasteMCPConnection) async throws -> [PastePinboardDescriptor]
    func pinboardContents(
        in pinboards: [PastePinboardDescriptor],
        using connection: PasteMCPConnection
    ) async throws -> PastePinboardContentDiscoveryResult
}

protocol PasteMCPConnectionStoring: Sendable {
    func load() async throws -> PasteMCPConnection?
    func save(_ connection: PasteMCPConnection) async throws
    func remove() async throws
}

enum PastePinboardMigrationError: LocalizedError, Equatable, Sendable {
    case invalidConnection
    case connectionMissing
    case unauthorized
    case serverUnavailable
    case invalidResponse
    case pinboardToolUnavailable
    case pinboardContentToolUnavailable
    case historyToolUnavailable
    case invalidDateRange
    case historyNotPreviewed
    case clipboardDisabled
    case libraryBusy

    var errorDescription: String? {
        switch self {
        case .invalidConnection:
            L10n.string("migration.paste.error.connection", "Server-URL oder Zugriffsschlüssel ist ungültig.")
        case .connectionMissing:
            L10n.string("migration.paste.error.missing", "Füge zuerst die lokale Paste-MCP-Verbindung ein.")
        case .unauthorized:
            L10n.string("migration.paste.error.unauthorized", "Paste hat den Zugriff abgelehnt. Erstelle die lokale Verbindung erneut.")
        case .serverUnavailable:
            L10n.string("migration.paste.error.unavailable", "Der lokale Paste-MCP-Server ist nicht erreichbar.")
        case .invalidResponse:
            L10n.string("migration.paste.error.response", "Paste hat eine nicht unterstützte Antwort geliefert.")
        case .pinboardToolUnavailable:
            L10n.string("migration.paste.error.tool", "Diese Paste-Version bietet keine lesende Pinnwandliste über MCP an.")
        case .pinboardContentToolUnavailable:
            L10n.string(
                "migration.paste.error.contentTool",
                "Diese Paste-Version bietet keinen lesenden Zugriff auf Pinnwand-Einträge über MCP an."
            )
        case .historyToolUnavailable:
            L10n.string(
                "migration.paste.history.error.tool",
                "Diese Paste-Version bietet keinen zeitlich begrenzbaren, lesenden Verlaufszugriff über MCP an."
            )
        case .invalidDateRange:
            L10n.string("migration.paste.history.error.range", "Der gewählte Zeitraum ist ungültig.")
        case .historyNotPreviewed:
            L10n.string("migration.paste.history.error.preview", "Prüfe den Zeitraum vor dem Import erneut.")
        case .clipboardDisabled:
            L10n.string(
                "migration.paste.history.error.clipboard",
                "Aktiviere zuerst den DisplayPilot-Zwischenablageverlauf und bestätige den Datenschutzhinweis."
            )
        case .libraryBusy:
            L10n.string("migration.paste.error.busy", "Die Zwischenablage-Bibliothek verarbeitet gerade eine andere Aktion.")
        }
    }
}
