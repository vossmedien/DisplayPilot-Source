import Foundation

enum PasteMCPHistoryResponseParser {
    static func pinboardSearchPage(
        in data: Data,
        sourcePinboardIdentifier: String,
        fallbackDate: Date
    ) throws -> PastePinboardSearchPage {
        let result = try resultObject(in: data)
        guard let payload = structuredPayload(in: result),
              let values = payload["items"] as? [Any]
        else { throw PastePinboardMigrationError.invalidResponse }

        var items: [PasteMCPHistorySearchItem] = []
        var malformedCount = 0
        var identifiers: Set<String> = []
        for value in values.prefix(100) {
            guard let object = value as? [String: Any],
                  let identifier = sanitizedString(object["id"], maximumLength: 256)
            else {
                malformedCount += 1
                continue
            }
            guard identifiers.insert(identifier).inserted else { continue }
            let sourceTimestamp = timestamp(in: object)
            items.append(PasteMCPHistorySearchItem(
                id: identifier,
                occurredAt: sourceTimestamp ?? fallbackDate,
                sourceApplicationName: sanitizedString(object["app"], maximumLength: 120),
                sourceDeviceName: sanitizedString(object["device"], maximumLength: 120),
                sourceType: sanitizedString(object["type"], maximumLength: 40)?.lowercased() ?? "text",
                sourcePinboardIdentifiers: [sourcePinboardIdentifier],
                hasSourceTimestamp: sourceTimestamp != nil
            ))
        }
        return PastePinboardSearchPage(
            items: items.sorted(by: newestFirst),
            malformedCount: malformedCount,
            hasMore: payload["hasMore"] as? Bool == true
        )
    }

    static func searchPage(
        in data: Data,
        startDate: Date,
        endDate: Date
    ) throws -> PasteMCPHistorySearchPage {
        let result = try resultObject(in: data)
        guard let payload = structuredPayload(in: result),
              let values = payload["items"] as? [Any]
        else { throw PastePinboardMigrationError.invalidResponse }

        var items: [PasteMCPHistorySearchItem] = []
        var malformedCount = 0
        var outOfRangeCount = 0
        var identifiers: Set<String> = []
        for value in values.prefix(100) {
            guard let object = value as? [String: Any],
                  let identifier = sanitizedString(object["id"], maximumLength: 256),
                  let occurredAt = timestamp(in: object)
            else {
                malformedCount += 1
                continue
            }
            guard occurredAt >= startDate, occurredAt < endDate else {
                outOfRangeCount += 1
                continue
            }
            guard identifiers.insert(identifier).inserted else { continue }
            items.append(PasteMCPHistorySearchItem(
                id: identifier,
                occurredAt: occurredAt,
                sourceApplicationName: sanitizedString(object["app"], maximumLength: 120),
                sourceDeviceName: sanitizedString(object["device"], maximumLength: 120),
                sourceType: sanitizedString(object["type"], maximumLength: 40)?.lowercased() ?? "text"
            ))
        }
        return PasteMCPHistorySearchPage(
            items: items.sorted(by: newestFirst),
            malformedCount: malformedCount,
            outOfRangeCount: outOfRangeCount,
            hasMore: payload["hasMore"] as? Bool == true
        )
    }

    static func entry(
        in data: Data,
        summary: PasteMCPHistorySearchItem
    ) throws -> PasteHistoryEntryDescriptor {
        let result = try resultObject(in: data)
        let representations = PasteMCPHistoryRepresentationParser.representations(
            in: result,
            identifier: summary.id,
            sourceType: summary.sourceType
        )
        guard !representations.isEmpty else { throw PastePinboardMigrationError.invalidResponse }
        return PasteHistoryEntryDescriptor(
            id: summary.id,
            occurredAt: summary.occurredAt,
            sourceBundleIdentifier: nil,
            sourceApplicationName: summary.sourceApplicationName,
            sourceDeviceName: summary.sourceDeviceName,
            representations: representations,
            pasteboardTypes: Set(representations.map(\.typeIdentifier)),
            sourcePinboardIdentifiers: summary.sourcePinboardIdentifiers
        )
    }

    private static func resultObject(in data: Data) throws -> [String: Any] {
        let root = try PasteMCPResponseParser.responseObject(from: data)
        guard root["error"] == nil,
              let result = root["result"] as? [String: Any],
              result["isError"] as? Bool != true
        else { throw PastePinboardMigrationError.invalidResponse }
        return result
    }

    private static func structuredPayload(in result: [String: Any]) -> [String: Any]? {
        if let structured = result["structuredContent"] as? [String: Any] { return structured }
        guard let blocks = result["content"] as? [[String: Any]] else { return nil }
        for block in blocks where block["type"] as? String == "text" {
            guard let text = block["text"] as? String,
                  let data = text.data(using: .utf8),
                  data.count <= PasteMCPProtocol.maximumResponseBytes,
                  let decoded = try? JSONSerialization.jsonObject(with: data),
                  let object = decoded as? [String: Any]
            else { continue }
            return object
        }
        return nil
    }

    private static func timestamp(in object: [String: Any]) -> Date? {
        let value = object["timestamp"] ?? object["copiedAt"] ?? object["createdAt"]
        if let number = value as? NSNumber {
            let raw = number.doubleValue
            return Date(timeIntervalSince1970: raw > 10_000_000_000 ? raw / 1_000 : raw)
        }
        guard let text = value as? String else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    private static func sanitizedString(_ value: Any?, maximumLength: Int) -> String? {
        guard let value = value as? String else { return nil }
        let filtered = value.unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) }
            .map(String.init)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !filtered.isEmpty else { return nil }
        return String(filtered.prefix(maximumLength))
    }

    private static func newestFirst(
        _ lhs: PasteMCPHistorySearchItem,
        _ rhs: PasteMCPHistorySearchItem
    ) -> Bool {
        lhs.occurredAt == rhs.occurredAt ? lhs.id < rhs.id : lhs.occurredAt > rhs.occurredAt
    }
}
