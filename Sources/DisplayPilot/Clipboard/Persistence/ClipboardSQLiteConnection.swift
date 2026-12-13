import Foundation
import SQLite3

final class ClipboardSQLiteConnection {
    private var database: OpaquePointer?

    init(url: URL, mode: ClipboardSQLiteOpenMode = .readWriteCreate) throws {
        let flags = mode.flags | SQLITE_OPEN_FULLMUTEX
        let status = sqlite3_open_v2(url.path, &database, flags, nil)
        guard status == SQLITE_OK, database != nil else {
            let code = status == SQLITE_OK ? SQLITE_CANTOPEN : status
            sqlite3_close(database)
            database = nil
            throw ClipboardDatabaseError.sqlite(operation: "open", code: code)
        }
        sqlite3_busy_timeout(database, 2_000)
    }

    deinit {
        sqlite3_close(database)
    }

    func execute(_ sql: String, operation: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(database, sql, nil, nil, &errorPointer)
        sqlite3_free(errorPointer)
        guard status == SQLITE_OK else { throw ClipboardDatabaseError.sqlite(operation: operation, code: status) }
    }

    func statement(_ sql: String, operation: String) throws -> ClipboardSQLiteStatement {
        var statement: OpaquePointer?
        let status = sqlite3_prepare_v2(database, sql, -1, &statement, nil)
        guard status == SQLITE_OK, let statement else {
            throw ClipboardDatabaseError.sqlite(operation: operation, code: status)
        }
        return ClipboardSQLiteStatement(statement: statement, operation: operation)
    }

    func scalarInt(_ sql: String, operation: String) throws -> Int {
        let statement = try statement(sql, operation: operation)
        guard try statement.step() else { throw ClipboardDatabaseError.missingResult(operation) }
        return Int(statement.int64(at: 0))
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE", operation: "begin transaction")
        do {
            let value = try body()
            try execute("COMMIT", operation: "commit transaction")
            return value
        } catch {
            try? execute("ROLLBACK", operation: "rollback transaction")
            throw error
        }
    }
}

enum ClipboardSQLiteOpenMode {
    case readWriteCreate
    case readOnly

    var flags: Int32 {
        switch self {
        case .readWriteCreate: SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE
        case .readOnly: SQLITE_OPEN_READONLY
        }
    }
}

final class ClipboardSQLiteStatement {
    private let statement: OpaquePointer
    private let operation: String
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(statement: OpaquePointer, operation: String) {
        self.statement = statement
        self.operation = operation
    }

    deinit { sqlite3_finalize(statement) }

    func bind(_ value: String?, at index: Int32) throws {
        let status = value.map { sqlite3_bind_text(statement, index, $0, -1, transient) }
            ?? sqlite3_bind_null(statement, index)
        try check(status)
    }

    func bind(_ value: Int64, at index: Int32) throws { try check(sqlite3_bind_int64(statement, index, value)) }
    func bind(_ value: Double, at index: Int32) throws { try check(sqlite3_bind_double(statement, index, value)) }

    func bind(_ value: Data, at index: Int32) throws {
        let status: Int32
        if value.isEmpty {
            status = sqlite3_bind_zeroblob(statement, index, 0)
        } else {
            status = value.withUnsafeBytes {
                sqlite3_bind_blob(statement, index, $0.baseAddress, Int32($0.count), transient)
            }
        }
        try check(status)
    }

    func step() throws -> Bool {
        let status = sqlite3_step(statement)
        if status == SQLITE_ROW { return true }
        if status == SQLITE_DONE { return false }
        throw ClipboardDatabaseError.sqlite(operation: operation, code: status)
    }

    func reset() throws {
        try check(sqlite3_reset(statement))
        try check(sqlite3_clear_bindings(statement))
    }

    func text(at index: Int32) -> String? {
        sqlite3_column_text(statement, index).map { String(cString: $0) }
    }

    func int64(at index: Int32) -> Int64 { sqlite3_column_int64(statement, index) }
    func double(at index: Int32) -> Double { sqlite3_column_double(statement, index) }

    func data(at index: Int32) -> Data {
        let count = Int(sqlite3_column_bytes(statement, index))
        guard count > 0, let bytes = sqlite3_column_blob(statement, index) else { return Data() }
        return Data(bytes: bytes, count: count)
    }

    private func check(_ status: Int32) throws {
        guard status == SQLITE_OK else { throw ClipboardDatabaseError.sqlite(operation: operation, code: status) }
    }
}

enum ClipboardDatabaseError: LocalizedError, Equatable {
    case sqlite(operation: String, code: Int32)
    case missingResult(String)
    case unsupportedSchema(Int)
    case corrupt
    case notPrepared

    var errorDescription: String? {
        switch self {
        case .sqlite(let operation, let code): return "Clipboard-Datenbankfehler bei \(operation) (SQLite \(code))."
        case .missingResult(let operation): return "Clipboard-Datenbank lieferte kein Ergebnis für \(operation)."
        case .unsupportedSchema(let version): return "Clipboard-Datenbankschema \(version) wird nicht unterstützt."
        case .corrupt: return "Die Clipboard-Datenbank ist beschädigt."
        case .notPrepared: return "Die Clipboard-Datenbank wurde noch nicht vorbereitet."
        }
    }
}
