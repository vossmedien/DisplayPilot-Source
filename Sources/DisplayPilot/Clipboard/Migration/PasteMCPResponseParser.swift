import Foundation

enum PasteMCPResponseParser {
    static func validate(_ data: Data) throws {
        let root = try responseObject(from: data)
        guard root["error"] == nil else { throw PastePinboardMigrationError.invalidResponse }
    }

    static func readOnlyPinboardToolName(in data: Data) throws -> String {
        let root = try responseObject(from: data)
        guard root["error"] == nil,
              let result = root["result"] as? [String: Any],
              let tools = result["tools"] as? [[String: Any]]
        else { throw PastePinboardMigrationError.invalidResponse }
        let candidates = tools.compactMap { tool -> (String, Int)? in
            guard (tool["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true,
                  let name = tool["name"] as? String,
                  isReadOnlyPinboardTool(name)
            else { return nil }
            let required = ((tool["inputSchema"] as? [String: Any])?["required"] as? [Any]) ?? []
            guard required.isEmpty else { return nil }
            return (name, score(name))
        }
        guard let selected = candidates.sorted(by: {
            $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1
        }).first else {
            throw PastePinboardMigrationError.pinboardToolUnavailable
        }
        return selected.0
    }

    static func pinboards(in data: Data) throws -> [PastePinboardDescriptor] {
        let root = try responseObject(from: data)
        guard root["error"] == nil,
              let result = root["result"] as? [String: Any]
        else { throw PastePinboardMigrationError.invalidResponse }
        if result["isError"] as? Bool == true { throw PastePinboardMigrationError.invalidResponse }

        var arrays: [[Any]] = []
        collectPinboardArrays(in: result["structuredContent"], acceptsDirectArray: true, into: &arrays)
        if let content = result["content"] as? [[String: Any]] {
            for value in content where value["type"] as? String == "text" {
                guard let text = value["text"] as? String,
                      let nestedData = text.data(using: .utf8),
                      nestedData.count <= PasteMCPProtocol.maximumResponseBytes,
                      let nested = try? JSONSerialization.jsonObject(with: nestedData)
                else { continue }
                collectPinboardArrays(in: nested, acceptsDirectArray: true, into: &arrays)
            }
        }
        guard !arrays.isEmpty else { throw PastePinboardMigrationError.invalidResponse }
        return descriptors(from: arrays.flatMap { $0 })
    }

    static func responseObject(from data: Data) throws -> [String: Any] {
        let payload = try JSONPayloadExtractor.payload(from: data)
        guard let object = try JSONSerialization.jsonObject(with: payload) as? [String: Any] else {
            throw PastePinboardMigrationError.invalidResponse
        }
        return object
    }

    private static func collectPinboardArrays(
        in value: Any?,
        acceptsDirectArray: Bool,
        into arrays: inout [[Any]]
    ) {
        if let array = value as? [Any], acceptsDirectArray {
            arrays.append(array)
            return
        }
        guard let object = value as? [String: Any] else { return }
        for (key, nested) in object {
            let normalized = key.lowercased()
            let isPinboardKey = normalized.contains("pinboard") || normalized == "boards"
            if let array = nested as? [Any], isPinboardKey {
                arrays.append(array)
            } else if normalized == "data" || normalized == "result" || normalized == "structuredcontent" {
                collectPinboardArrays(in: nested, acceptsDirectArray: true, into: &arrays)
            }
        }
    }

    private static func descriptors(from values: [Any]) -> [PastePinboardDescriptor] {
        var seenNames: Set<String> = []
        return values.prefix(500).enumerated().compactMap { index, value in
            guard let object = value as? [String: Any],
                  let rawName = (object["name"] as? String) ?? (object["title"] as? String),
                  let name = sanitizedName(rawName)
            else { return nil }
            let normalized = name.folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            guard seenNames.insert(normalized).inserted else { return nil }
            let identifier = ["id", "identifier", "uuid"].compactMap { object[$0] as? String }.first
            let color = ["colorHex", "hexColor", "color"].compactMap { object[$0] as? String }
                .compactMap(validatedColor).first ?? "#5E5CE6"
            let itemCount = ["itemCount", "count", "itemsCount"]
                .compactMap { object[$0] as? NSNumber }
                .map(\.intValue)
                .first ?? 0
            return PastePinboardDescriptor(
                sourceIdentifier: identifier.map { String($0.prefix(256)) },
                name: name,
                colorHex: color,
                sourceOrder: index,
                itemCount: min(max(itemCount, 0), 100_000)
            )
        }
    }

    private static func sanitizedName(_ value: String) -> String? {
        let controls = CharacterSet.controlCharacters
        let filtered = value.unicodeScalars.filter { !controls.contains($0) }.map(String.init).joined()
        let name = String(filtered.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).prefix(80))
        return name.isEmpty ? nil : name
    }

    private static func validatedColor(_ value: String) -> String? {
        let color = value.uppercased()
        guard color.range(of: "^#[0-9A-F]{6}$", options: .regularExpression) != nil else { return nil }
        return color
    }

    private static func isReadOnlyPinboardTool(_ name: String) -> Bool {
        let value = name.lowercased()
        let forbidden = ["create", "delete", "remove", "update", "rename", "move", "add", "item", "history"]
        guard value.contains("pinboard"), !forbidden.contains(where: value.contains) else { return false }
        return value == "pinboards" || ["list", "get", "read", "fetch"].contains(where: value.contains)
    }

    private static func score(_ name: String) -> Int {
        let value = name.lowercased()
        if value == "list_pinboards" || value == "paste_list_pinboards" { return 100 }
        if value.contains("list") { return 80 }
        if value.contains("get") || value.contains("read") { return 60 }
        return 40
    }
}

private enum JSONPayloadExtractor {
    static func payload(from data: Data) throws -> Data {
        guard let text = String(data: data, encoding: .utf8) else {
            throw PastePinboardMigrationError.invalidResponse
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") { return Data(trimmed.utf8) }
        let events = trimmed.components(separatedBy: "\n\n")
        for event in events.reversed() {
            let value = event.split(separator: "\n")
                .filter { $0.hasPrefix("data:") }
                .map { $0.dropFirst(5).trimmingCharacters(in: .whitespaces) }
                .joined(separator: "\n")
            if value.hasPrefix("{") { return Data(value.utf8) }
        }
        throw PastePinboardMigrationError.invalidResponse
    }
}
