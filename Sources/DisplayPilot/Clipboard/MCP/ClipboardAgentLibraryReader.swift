import Foundation

actor ClipboardAgentLibraryReader {
    let repository: any ClipboardRepositoryAccess
    private let snippets: ClipboardMCPServer
    private let detector = ClipboardSecretDetector()

    init(repository: any ClipboardRepositoryAccess) {
        self.repository = repository
        snippets = ClipboardMCPServer(repository: repository, isEnabled: true)
    }

    func read(name: String, arguments: Data, permissions: ClipboardAgentSettings) async throws -> Data {
        try await repository.prepare()
        guard let values = try JSONSerialization.jsonObject(with: arguments) as? [String: Any] else {
            throw ClipboardMCPError.invalidParameters
        }
        try ClipboardAgentInput.validate(name: name, arguments: values)
        if ["list_clipboard_collections", "list_clipboard_snippets", "get_clipboard_snippet"].contains(name) {
            let before = try await repository.collections().filter(\.isSharedWithMCP)
            let response = try await snippets.executeSharedTool(name: name, arguments: arguments)
            let after = try await repository.collections().filter(\.isSharedWithMCP)
            guard before == after else { throw ClipboardMCPError.denied }
            if name == "get_clipboard_snippet", let id = values["id"] as? String {
                guard let current = try await repository.snippets().first(where: { $0.id == id }),
                      !current.collectionIDs.isDisjoint(with: Set(after.map(\.id))) else {
                    throw ClipboardMCPError.notFound
                }
            }
            return response
        }
        switch name {
        case "list_clipboard_items":
            return try await listItems(values, permissions: permissions)
        case "get_clipboard_item":
            guard let id = values["id"] as? String,
                  let item = try await repository.item(id: id), permissions.permits(item) else {
                throw ClipboardMCPError.notFound
            }
            let text = try exposedText(item)
            guard let current = try await repository.item(id: id), current == item,
                  permissions.permits(current) else { throw ClipboardMCPError.denied }
            return try ClipboardAgentEncoding.toolResult(["id": id, "kind": item.kind.rawValue, "text": text])
        default:
            throw ClipboardMCPError.methodNotFound
        }
    }

    private func listItems(_ values: [String: Any], permissions: ClipboardAgentSettings) async throws -> Data {
        let query = values["query"] as? String ?? ""
        let limit = values["limit"] as? Int ?? 20
        var itemsByID: [String: ClipboardItem] = [:]
        // Never query the entire history. Direct IDs and allowed collection queries
        // are the only retrieval paths, even when the search term is empty.
        for id in permissions.historyItemIDs.sorted().prefix(500) {
            guard let item = try await repository.item(id: id), permissions.permits(item),
                  (query.isEmpty || item.searchableText.localizedCaseInsensitiveContains(query)
                    || item.displayName?.localizedCaseInsensitiveContains(query) == true),
                  (try? exposedText(item)) != nil else { continue }
            itemsByID[id] = item
        }
        for id in permissions.historyCollectionIDs.sorted().prefix(100) {
            let items = try await repository.items(
                inCollection: id, matching: ClipboardSearchQuery(text: query, limit: limit), beforeSequence: nil
            )
            for item in items where permissions.permits(item) && (try? exposedText(item)) != nil {
                itemsByID[item.id] = item
            }
        }
        var result: [[String: Any]] = []
        for item in itemsByID.values.sorted(by: { $0.sequence > $1.sequence }).prefix(limit) {
            guard let current = try await repository.item(id: item.id), current == item,
                  permissions.permits(current) else { throw ClipboardMCPError.denied }
            result.append([
                "id": item.id, "kind": item.kind.rawValue,
                "name": String((item.displayName ?? item.kind.rawValue).prefix(160))
            ])
        }
        return try ClipboardAgentEncoding.toolResult(["items": result])
    }

    private func exposedText(_ item: ClipboardItem) throws -> String {
        guard [.text, .richText, .link, .color].contains(item.kind),
              let representation = item.representations.first(where: { [.plainText, .url, .color].contains($0.kind) }),
              representation.data.count <= 262_144,
              let text = representation.stringValue,
              !detector.containsLikelySecret(in: text),
              !detector.containsLikelySecret(in: item.displayName ?? "") else {
            throw ClipboardMCPError.unsupportedContent
        }
        return text
    }
}
