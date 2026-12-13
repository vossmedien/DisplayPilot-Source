import Foundation

extension ClipboardMCPServer {
    func listSnippets(
        arguments: [String: Any],
        sharedCollections: [ClipboardCollection]
    ) async throws -> [String: Any] {
        guard let repository else { throw ClipboardMCPError.appUnavailable }
        let sharedIDs = Set(sharedCollections.map(\.id))
        let requestedCollection = arguments["collection_id"] as? String
        if let requestedCollection, !sharedIDs.contains(requestedCollection) {
            throw ClipboardMCPError.notFound
        }
        let query = (arguments["query"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let requestedLimit = arguments["limit"] as? Int ?? 20
        let limit = min(max(requestedLimit, 1), 50)
        let snippets = try await repository.snippets().filter { snippet in
            let allowedIDs = snippet.collectionIDs.intersection(sharedIDs)
            guard !allowedIDs.isEmpty else { return false }
            if let requestedCollection, !allowedIDs.contains(requestedCollection) { return false }
            return query.isEmpty
                || snippet.name.lowercased().contains(query)
                || snippet.keyword?.lowercased().contains(query) == true
        }.prefix(limit)
        return toolResult(snippets.map { snippet in
            [
                "id": snippet.id,
                "name": snippet.name,
                "keyword": snippet.keyword ?? NSNull(),
                "collection_ids": Array(snippet.collectionIDs.intersection(sharedIDs)).sorted()
            ] as [String: Any]
        })
    }

    func getSnippet(
        arguments: [String: Any],
        sharedCollections: [ClipboardCollection]
    ) async throws -> [String: Any] {
        guard let repository else { throw ClipboardMCPError.appUnavailable }
        guard let identifier = arguments["id"] as? String, !identifier.isEmpty else {
            throw ClipboardMCPError.invalidParameters
        }
        let sharedIDs = Set(sharedCollections.map(\.id))
        guard let snippet = try await repository.snippets().first(where: {
            $0.id == identifier && !$0.collectionIDs.isDisjoint(with: sharedIDs)
        }) else { throw ClipboardMCPError.notFound }
        return toolResult([
            "id": snippet.id,
            "name": snippet.name,
            "template": snippet.template,
            "format": snippet.format.rawValue,
            "collection_ids": Array(snippet.collectionIDs.intersection(sharedIDs)).sorted()
        ])
    }

    func toolResult(_ structuredContent: Any) -> [String: Any] {
        let data = (try? JSONSerialization.data(withJSONObject: structuredContent, options: [.sortedKeys])) ?? Data("null".utf8)
        let text = String(decoding: data, as: UTF8.self)
        return [
            "content": [["type": "text", "text": text]],
            "structuredContent": structuredContent,
            "isError": false
        ]
    }
}

enum ClipboardMCPToolCatalog {
    static var definitions: [[String: Any]] { [
        tool(
            name: "list_clipboard_collections",
            description: "List only snippet collections explicitly shared with local AI tools.",
            properties: [:]
        ),
        tool(
            name: "list_clipboard_snippets",
            description: "List snippet metadata from explicitly shared collections. Clipboard history is never exposed.",
            properties: [
                "collection_id": ["type": "string"],
                "query": ["type": "string"],
                "limit": ["type": "integer", "minimum": 1, "maximum": 50]
            ]
        ),
        tool(
            name: "get_clipboard_snippet",
            description: "Read one snippet only when it belongs to an explicitly shared collection.",
            properties: ["id": ["type": "string"]],
            required: ["id"]
        )
    ] }

    static func tool(
        name: String,
        description: String,
        properties: [String: Any],
        required: [String] = []
    ) -> [String: Any] {
        var schema: [String: Any] = [
            "type": "object",
            "properties": properties,
            "additionalProperties": false
        ]
        if !required.isEmpty { schema["required"] = required }
        return [
            "name": name,
            "description": description,
            "inputSchema": schema,
            "annotations": ["readOnlyHint": true, "destructiveHint": false, "openWorldHint": false]
        ]
    }
}
