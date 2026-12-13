import Foundation

extension SQLiteClipboardRepository {
    func activeStack() async throws -> ClipboardStack? {
        let connection = try preparedConnection()
        let statement = try connection.statement(
            "SELECT id, encrypted_payload FROM clipboard_stacks ORDER BY updated_at DESC LIMIT 1",
            operation: "read active clipboard stack"
        )
        guard try statement.step(), let id = statement.text(at: 0) else { return nil }
        let plaintext = try await crypto.open(
            statement.data(at: 1),
            purpose: .stack,
            authenticatedContext: stackContext(id: id)
        )
        let stack = try PropertyListDecoder().decode(ClipboardStack.self, from: plaintext)
        guard stack.id == id else { throw ClipboardDatabaseError.corrupt }
        return stack.isActive ? stack : nil
    }

    func saveStackSerialized(_ stack: ClipboardStack) async throws {
        try Task.checkCancellation()
        var normalized = stack
        normalized.removeMissingItems(Set(normalized.itemIDs))
        guard normalized.isActive else {
            try await deleteStackSerialized(id: stack.id)
            return
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let encrypted = try await crypto.seal(
            try encoder.encode(normalized),
            purpose: .stack,
            authenticatedContext: stackContext(id: normalized.id)
        )
        try Task.checkCancellation()
        let connection = try preparedConnection()
        try connection.transaction {
            try connection.execute("DELETE FROM clipboard_stacks", operation: "replace active clipboard stack")
            let statement = try connection.statement(
                "INSERT INTO clipboard_stacks(id, encrypted_payload, updated_at) VALUES(?, ?, ?)",
                operation: "save active clipboard stack"
            )
            try statement.bind(normalized.id, at: 1)
            try statement.bind(encrypted, at: 2)
            try statement.bind(Date().timeIntervalSince1970, at: 3)
            _ = try statement.step()
        }
    }

    func deleteStackSerialized(id: String) async throws {
        try Task.checkCancellation()
        let connection = try preparedConnection()
        let statement = try connection.statement(
            "DELETE FROM clipboard_stacks WHERE id = ?",
            operation: "delete clipboard stack"
        )
        try statement.bind(id, at: 1)
        _ = try statement.step()
    }

    func stackContext(id: String) -> Data {
        Data("stack|\(id)|schema:1".utf8)
    }
}
