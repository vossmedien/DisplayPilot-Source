import Foundation

struct ClipboardStackRewrite {
    var id: String
    var encryptedPayload: Data?
}

extension SQLiteClipboardRepository {
    func stackRewrites(
        replacing duplicateIDs: Set<String>,
        with survivorID: String,
        connection: ClipboardSQLiteConnection
    ) async throws -> [ClipboardStackRewrite] {
        guard !duplicateIDs.isEmpty else { return [] }
        let statement = try connection.statement(
            "SELECT id, encrypted_payload FROM clipboard_stacks ORDER BY id ASC",
            operation: "read stacks for semantic duplicate rebind"
        )
        var rows: [(String, Data)] = []
        while try statement.step() {
            guard let identifier = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            rows.append((identifier, statement.data(at: 1)))
        }

        var rewrites: [ClipboardStackRewrite] = []
        for (identifier, encrypted) in rows {
            let plaintext = try await crypto.open(
                encrypted,
                purpose: .stack,
                authenticatedContext: stackContext(id: identifier)
            )
            let stack = try PropertyListDecoder().decode(ClipboardStack.self, from: plaintext)
            guard stack.id == identifier else { throw ClipboardDatabaseError.corrupt }
            let remaining = reboundStackItemIDs(
                stack.remainingItemIDs,
                replacing: duplicateIDs,
                with: survivorID
            )
            guard remaining != stack.remainingItemIDs else { continue }
            guard !remaining.isEmpty else {
                rewrites.append(ClipboardStackRewrite(id: identifier, encryptedPayload: nil))
                continue
            }
            let storedOrder: [String] = stack.direction == .firstInFirstOut
                ? remaining
                : Array(remaining.reversed())
            let rewritten = ClipboardStack(
                id: stack.id,
                itemIDs: storedOrder,
                direction: stack.direction,
                isActive: stack.isActive
            )
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let payload = try await crypto.seal(
                try encoder.encode(rewritten),
                purpose: .stack,
                authenticatedContext: stackContext(id: identifier)
            )
            rewrites.append(ClipboardStackRewrite(id: identifier, encryptedPayload: payload))
        }
        return rewrites
    }

    private func reboundStackItemIDs(
        _ itemIDs: [String],
        replacing duplicateIDs: Set<String>,
        with survivorID: String
    ) -> [String] {
        var seen: Set<String> = []
        return itemIDs.compactMap { identifier in
            let rebound = duplicateIDs.contains(identifier) ? survivorID : identifier
            return seen.insert(rebound).inserted ? rebound : nil
        }
    }
}
