import Foundation

actor SQLiteClipboardRepository: ClipboardRepository, ClipboardSearching {
    let locations: ClipboardStorageLocations
    let crypto: any ClipboardCryptographic
    let blobStore: any ClipboardBlobStoring
    let blindIndex: any ClipboardBlindIndexing
    let fileManager: FileManager
    let inlineRepresentationLimit: Int
    let mutationGate = ClipboardRepositoryMutationGate()
    var connection: ClipboardSQLiteConnection?
    var searchReader: ClipboardSQLiteSearchReader?
    var isPrepared = false
    var tracksHistorySync = false
    var appliesRemoteHistory = false

    init(
        locations: ClipboardStorageLocations,
        crypto: any ClipboardCryptographic,
        blobStore: (any ClipboardBlobStoring)? = nil,
        blindIndex: (any ClipboardBlindIndexing)? = nil,
        fileManager: FileManager = .default,
        inlineRepresentationLimit: Int = 64 * 1_024
    ) {
        self.locations = locations
        self.crypto = crypto
        self.blobStore = blobStore ?? EncryptedClipboardBlobStore(directory: locations.blobDirectory, crypto: crypto)
        self.blindIndex = blindIndex ?? ClipboardBlindIndexService(crypto: crypto)
        self.fileManager = fileManager
        self.inlineRepresentationLimit = max(inlineRepresentationLimit, 1_024)
    }

    func prepare() async throws {
        guard !isPrepared else { return }
        await mutationGate.acquire()
        if isPrepared {
            await mutationGate.release()
            return
        }
        do {
            try Task.checkCancellation()
            try await prepareSerialized()
            await mutationGate.release()
        } catch {
            await mutationGate.release()
            throw error
        }
    }

    func prepareSerialized() async throws {
        try fileManager.createDirectory(at: locations.rootDirectory, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locations.rootDirectory.path)
        let next = try ClipboardSQLiteConnection(url: locations.databaseURL)
        do {
            try next.execute("PRAGMA journal_mode=WAL", operation: "enable WAL")
            try next.execute("PRAGMA synchronous=NORMAL", operation: "set sync mode")
            try next.execute("PRAGMA foreign_keys=ON", operation: "enable foreign keys")
            try next.execute("PRAGMA secure_delete=ON", operation: "enable secure delete")
            try next.execute("PRAGMA trusted_schema=OFF", operation: "disable trusted schema")
            try ClipboardDatabaseSchema.migrate(next)
            connection = next
            try refreshHistorySyncTrackingState(connection: next)
            try await migrateSemanticContentIdentityIfNeeded(connection: next)
            try await migrateSearchIndexIfNeeded(connection: next)
            guard try quickCheck(connection: next) else { throw ClipboardDatabaseError.corrupt }
            searchReader = try ClipboardSQLiteSearchReader(databaseURL: locations.databaseURL)
            try secureDatabaseFilePermissions()
            isPrepared = true
        } catch {
            connection = nil
            searchReader = nil
            isPrepared = false
            throw error
        }
    }

    private func secureDatabaseFilePermissions() throws {
        let paths = [
            locations.databaseURL.path,
            locations.databaseURL.path + "-wal",
            locations.databaseURL.path + "-shm"
        ]
        for path in paths where fileManager.fileExists(atPath: path) {
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
    }

    func health() async -> ClipboardDatabaseHealth {
        guard let connection else { return .unavailable }
        do {
            let version = try connection.scalarInt("PRAGMA user_version", operation: "read schema health")
            if version > ClipboardDatabaseSchema.currentVersion { return .requiresMigration(foundVersion: version) }
            guard try quickCheck(connection: connection) else { return .corrupt }
            let statement = try connection.statement(
                "\(Self.rowSelect) ORDER BY sequence DESC LIMIT 1",
                operation: "read health item"
            )
            if try statement.step() {
                do {
                    _ = try await decode(row: row(from: statement))
                } catch is ClipboardDatabaseError {
                    return .corrupt
                } catch {
                    return .encryptionUnavailable
                }
            }
            return .healthy(schemaVersion: version)
        } catch {
            return .corrupt
        }
    }

    func clearSensitiveCache() async {
        await crypto.clearCachedKeys()
    }

    func item(id: String) async throws -> ClipboardItem? {
        let connection = try preparedConnection()
        let statement = try connection.statement("\(Self.rowSelect) WHERE id = ? LIMIT 1", operation: "read item")
        try statement.bind(id, at: 1)
        guard try statement.step() else { return nil }
        return try await decode(row: row(from: statement))
    }

    func recent(limit: Int, beforeSequence: Int64?) async throws -> [ClipboardItem] {
        let connection = try preparedConnection()
        let boundedLimit = min(max(limit, 1), 500)
        let sql = beforeSequence == nil
            ? "\(Self.rowSelect) ORDER BY sequence DESC LIMIT ?"
            : "\(Self.rowSelect) WHERE sequence < ? ORDER BY sequence DESC LIMIT ?"
        let statement = try connection.statement(sql, operation: "read recent items")
        if let beforeSequence {
            try statement.bind(beforeSequence, at: 1)
            try statement.bind(Int64(boundedLimit), at: 2)
        } else {
            try statement.bind(Int64(boundedLimit), at: 1)
        }
        return try await decodeRows(from: statement)
    }

    static let rowSelect = """
    SELECT id, sequence, occurred_at, observed_at, first_copied_at, last_copied_at,
           kind, is_pinned, copy_count, fingerprint, encrypted_payload, storage_bytes
    FROM clipboard_items
    """

    func preparedConnection() throws -> ClipboardSQLiteConnection {
        guard let connection else { throw ClipboardDatabaseError.notPrepared }
        return connection
    }

    func preparedSearchReader() throws -> ClipboardSQLiteSearchReader {
        guard let searchReader else { throw ClipboardDatabaseError.notPrepared }
        return searchReader
    }

    private func quickCheck(connection: ClipboardSQLiteConnection) throws -> Bool {
        let statement = try connection.statement("PRAGMA quick_check", operation: "quick check")
        return try statement.step() && statement.text(at: 0) == "ok"
    }

    func maximumSequence(connection: ClipboardSQLiteConnection) throws -> Int64 {
        let statement = try connection.statement("SELECT COALESCE(MAX(sequence), 0) FROM clipboard_items", operation: "read sequence")
        guard try statement.step() else { return 0 }
        return statement.int64(at: 0)
    }

    func minimumSequence(connection: ClipboardSQLiteConnection) throws -> Int64 {
        let statement = try connection.statement(
            "SELECT COALESCE(MIN(sequence), 0) FROM clipboard_items",
            operation: "read minimum sequence"
        )
        guard try statement.step() else { return 0 }
        return statement.int64(at: 0)
    }

    func itemID(forFingerprint fingerprint: Data, connection: ClipboardSQLiteConnection) throws -> String? {
        let statement = try connection.statement(
            "SELECT id FROM clipboard_items WHERE fingerprint = ? LIMIT 1",
            operation: "find duplicate"
        )
        try statement.bind(fingerprint, at: 1)
        return try statement.step() ? statement.text(at: 0) : nil
    }

    func withSerializedMutation<Value>(
        _ operation: () async throws -> Value
    ) async throws -> Value {
        await mutationGate.acquire()
        do {
            try Task.checkCancellation()
            let value = try await operation()
            await mutationGate.release()
            return value
        } catch {
            await mutationGate.release()
            throw error
        }
    }
}
