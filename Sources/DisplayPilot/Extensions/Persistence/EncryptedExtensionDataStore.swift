import Foundation

struct ExtensionDataStorageLocations: Equatable, Sendable {
    let rootDirectory: URL
    let databaseURL: URL

    static func applicationSupport(fileManager: FileManager = .default) throws -> ExtensionDataStorageLocations {
        let base = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let root = base.appendingPathComponent("DisplayPilot/Extensions", isDirectory: true)
        return ExtensionDataStorageLocations(
            rootDirectory: root,
            databaseURL: root.appendingPathComponent("extensions.sqlite3")
        )
    }

    static func temporary(root: URL) -> ExtensionDataStorageLocations {
        ExtensionDataStorageLocations(rootDirectory: root, databaseURL: root.appendingPathComponent("extensions.sqlite3"))
    }
}

actor EncryptedExtensionDataStore: ExtensionDataStoring {
    private static let schemaVersion = 1
    private static let maximumRecordsPerExtension = 5_000

    private let locations: ExtensionDataStorageLocations
    private let crypto: any ExtensionDataCryptographic
    private let fileManager: FileManager
    private var connection: ClipboardSQLiteConnection?

    init(
        locations: ExtensionDataStorageLocations,
        crypto: any ExtensionDataCryptographic = ExtensionDataCryptoService(),
        fileManager: FileManager = .default
    ) {
        self.locations = locations
        self.crypto = crypto
        self.fileManager = fileManager
    }

    func prepare() throws {
        guard connection == nil else { return }
        try fileManager.createDirectory(at: locations.rootDirectory, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locations.rootDirectory.path)
        let next = try ClipboardSQLiteConnection(url: locations.databaseURL)
        try next.execute("PRAGMA journal_mode=WAL", operation: "enable extension WAL")
        try next.execute("PRAGMA synchronous=NORMAL", operation: "set extension sync mode")
        try next.execute("PRAGMA secure_delete=ON", operation: "enable extension secure delete")
        try next.execute("PRAGMA trusted_schema=OFF", operation: "disable extension trusted schema")
        let version = try next.scalarInt("PRAGMA user_version", operation: "read extension schema")
        guard version <= Self.schemaVersion else { throw ClipboardDatabaseError.unsupportedSchema(version) }
        if version == 0 {
            try next.execute(
                """
                CREATE TABLE extension_records (
                    extension_id TEXT NOT NULL,
                    record_key TEXT NOT NULL,
                    encrypted_payload BLOB NOT NULL,
                    updated_at REAL NOT NULL,
                    PRIMARY KEY (extension_id, record_key)
                ) STRICT
                """,
                operation: "create extension records"
            )
            try next.execute("PRAGMA user_version=1", operation: "set extension schema")
        }
        connection = next
        try secureFilePermissions()
    }

    func data(forKey key: String, extensionID: DisplayPilotExtensionID) async throws -> Data? {
        try validate(extensionID: extensionID, key: key)
        let statement = try preparedConnection().statement(
            "SELECT encrypted_payload FROM extension_records WHERE extension_id = ? AND record_key = ? LIMIT 1",
            operation: "read extension data"
        )
        try statement.bind(extensionID.rawValue, at: 1)
        try statement.bind(key, at: 2)
        guard try statement.step() else { return nil }
        return try await crypto.open(statement.data(at: 0), authenticatedContext: authenticatedContext(extensionID: extensionID, key: key))
    }

    func setData(_ data: Data, forKey key: String, extensionID: DisplayPilotExtensionID) async throws {
        try validate(extensionID: extensionID, key: key)
        guard data.count <= ExtensionPlatformLimits.maximumStoredRecordBytes else {
            throw DisplayPilotExtensionError.storageLimitExceeded
        }
        let connection = try preparedConnection()
        if try !recordExists(extensionID: extensionID, key: key, connection: connection),
           try recordCount(extensionID: extensionID, connection: connection) >= Self.maximumRecordsPerExtension {
            throw DisplayPilotExtensionError.storageLimitExceeded
        }
        let encrypted = try await crypto.seal(data, authenticatedContext: authenticatedContext(extensionID: extensionID, key: key))
        let statement = try connection.statement(
            """
            INSERT INTO extension_records (extension_id, record_key, encrypted_payload, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(extension_id, record_key) DO UPDATE SET
                encrypted_payload = excluded.encrypted_payload,
                updated_at = excluded.updated_at
            """,
            operation: "write extension data"
        )
        try statement.bind(extensionID.rawValue, at: 1)
        try statement.bind(key, at: 2)
        try statement.bind(encrypted, at: 3)
        try statement.bind(Date().timeIntervalSince1970, at: 4)
        _ = try statement.step()
        try secureFilePermissions()
    }

    func keys(extensionID: DisplayPilotExtensionID) throws -> [String] {
        try validate(extensionID: extensionID, key: "keys")
        let statement = try preparedConnection().statement(
            "SELECT record_key FROM extension_records WHERE extension_id = ? ORDER BY record_key ASC LIMIT 5000",
            operation: "list extension keys"
        )
        try statement.bind(extensionID.rawValue, at: 1)
        var result: [String] = []
        while try statement.step() {
            if let key = statement.text(at: 0) { result.append(key) }
        }
        return result
    }

    func removeData(forKey key: String, extensionID: DisplayPilotExtensionID) throws {
        try validate(extensionID: extensionID, key: key)
        let statement = try preparedConnection().statement(
            "DELETE FROM extension_records WHERE extension_id = ? AND record_key = ?",
            operation: "delete extension data"
        )
        try statement.bind(extensionID.rawValue, at: 1)
        try statement.bind(key, at: 2)
        _ = try statement.step()
    }

    func reset(extensionID: DisplayPilotExtensionID) throws {
        try validate(extensionID: extensionID, key: "reset")
        let statement = try preparedConnection().statement(
            "DELETE FROM extension_records WHERE extension_id = ?",
            operation: "reset extension data"
        )
        try statement.bind(extensionID.rawValue, at: 1)
        _ = try statement.step()
    }

    func close() async {
        connection = nil
        await crypto.clearCachedKey()
    }

    private func preparedConnection() throws -> ClipboardSQLiteConnection {
        guard let connection else { throw ClipboardDatabaseError.notPrepared }
        return connection
    }

    private func validate(extensionID: DisplayPilotExtensionID, key: String) throws {
        let validID = extensionID.rawValue.count <= 256 &&
            extensionID.rawValue.range(of: #"^[a-z0-9][a-z0-9.-]+$"#, options: .regularExpression) != nil
        let validKey = key.count <= ExtensionPlatformLimits.maximumKeyCharacters &&
            key.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil
        guard validID, validKey else { throw DisplayPilotExtensionError.invalidStorageKey }
    }

    private func authenticatedContext(extensionID: DisplayPilotExtensionID, key: String) -> Data {
        Data("DisplayPilot.Extensions.v1\0\(extensionID.rawValue)\0\(key)".utf8)
    }

    private func recordExists(
        extensionID: DisplayPilotExtensionID,
        key: String,
        connection: ClipboardSQLiteConnection
    ) throws -> Bool {
        let statement = try connection.statement(
            "SELECT 1 FROM extension_records WHERE extension_id = ? AND record_key = ? LIMIT 1",
            operation: "check extension record"
        )
        try statement.bind(extensionID.rawValue, at: 1)
        try statement.bind(key, at: 2)
        return try statement.step()
    }

    private func recordCount(
        extensionID: DisplayPilotExtensionID,
        connection: ClipboardSQLiteConnection
    ) throws -> Int {
        let statement = try connection.statement(
            "SELECT COUNT(*) FROM extension_records WHERE extension_id = ?",
            operation: "count extension records"
        )
        try statement.bind(extensionID.rawValue, at: 1)
        guard try statement.step() else { return 0 }
        return Int(statement.int64(at: 0))
    }

    private func secureFilePermissions() throws {
        for path in [locations.databaseURL.path, locations.databaseURL.path + "-wal", locations.databaseURL.path + "-shm"]
        where fileManager.fileExists(atPath: path) {
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
    }
}
