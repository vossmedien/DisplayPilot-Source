import Foundation

struct PasteMCPHistoryToolSelection: Equatable, Sendable {
    var searchToolName: String
    var readToolName: String
    var dateFromArgument: String
    var dateToArgument: String
    var limitArgument: String
    var itemIdentifierArgument: String
    var pinboardIdentifierArgument: String?
    var pageLimit: Int

    func searchArguments(startDate: Date, endDate: Date) -> [String: Any] {
        [
            dateFromArgument: PasteMCPDateFormatter.string(from: startDate),
            dateToArgument: PasteMCPDateFormatter.string(from: endDate),
            limitArgument: pageLimit
        ]
    }

    func readArguments(itemIdentifier: String) -> [String: Any] {
        [itemIdentifierArgument: itemIdentifier]
    }

    func pinboardSearchArguments(pinboardIdentifier: String) throws -> [String: Any] {
        guard let pinboardIdentifierArgument else {
            throw PastePinboardMigrationError.pinboardContentToolUnavailable
        }
        return [
            pinboardIdentifierArgument: pinboardIdentifier,
            limitArgument: pageLimit
        ]
    }
}

enum PasteMCPHistoryToolSelector {
    static func select(in data: Data) throws -> PasteMCPHistoryToolSelection {
        let root = try PasteMCPResponseParser.responseObject(from: data)
        guard root["error"] == nil,
              let result = root["result"] as? [String: Any],
              let tools = result["tools"] as? [[String: Any]]
        else { throw PastePinboardMigrationError.invalidResponse }

        guard let search = searchCandidates(in: tools).sorted(by: preferredTool).first,
              let read = readCandidates(in: tools).sorted(by: preferredTool).first
        else { throw PastePinboardMigrationError.historyToolUnavailable }

        return PasteMCPHistoryToolSelection(
            searchToolName: search.name,
            readToolName: read.name,
            dateFromArgument: search.dateFromArgument,
            dateToArgument: search.dateToArgument,
            limitArgument: search.limitArgument,
            itemIdentifierArgument: read.identifierArgument,
            pinboardIdentifierArgument: search.pinboardIdentifierArgument,
            pageLimit: search.pageLimit
        )
    }

    static func selectForPinboardContents(in data: Data) throws -> PasteMCPHistoryToolSelection {
        do {
            let selection = try select(in: data)
            guard selection.pinboardIdentifierArgument != nil else {
                throw PastePinboardMigrationError.pinboardContentToolUnavailable
            }
            return selection
        } catch PastePinboardMigrationError.historyToolUnavailable {
            throw PastePinboardMigrationError.pinboardContentToolUnavailable
        }
    }

    private static func searchCandidates(in tools: [[String: Any]]) -> [SearchCandidate] {
        tools.compactMap { tool in
            guard isReadOnly(tool),
                  let name = tool["name"] as? String,
                  isSearchTool(name),
                  let schema = tool["inputSchema"] as? [String: Any],
                  let properties = schema["properties"] as? [String: Any],
                  let dateFrom = propertyName(in: properties, matching: ["datefrom", "from", "after", "since"]),
                  let dateTo = propertyName(in: properties, matching: ["dateto", "to", "before", "until"]),
                  let limit = propertyName(in: properties, matching: ["limit", "count", "pagesize", "maxresults"]),
                  requiredArguments(in: schema).isSubset(of: [dateFrom, dateTo, limit])
            else { return nil }

            let limitSchema = properties[limit] as? [String: Any]
            let declaredMaximum = (limitSchema?["maximum"] as? NSNumber)?.intValue ?? 100
            let declaredMinimum = (limitSchema?["minimum"] as? NSNumber)?.intValue ?? 1
            let pageLimit = min(max(100, declaredMinimum), max(declaredMaximum, declaredMinimum))
            guard pageLimit > 0, pageLimit <= 100 else { return nil }
            let pinboardIdentifier = propertyName(
                in: properties,
                matching: ["pinboardid", "boardid", "collectionid"]
            )
            return SearchCandidate(
                name: name,
                dateFromArgument: dateFrom,
                dateToArgument: dateTo,
                limitArgument: limit,
                pinboardIdentifierArgument: pinboardIdentifier,
                pageLimit: pageLimit,
                score: searchScore(name)
            )
        }
    }

    private static func readCandidates(in tools: [[String: Any]]) -> [ReadCandidate] {
        tools.compactMap { tool in
            guard isReadOnly(tool),
                  let name = tool["name"] as? String,
                  isReadItemTool(name),
                  let schema = tool["inputSchema"] as? [String: Any],
                  let properties = schema["properties"] as? [String: Any],
                  let identifier = propertyName(in: properties, matching: ["id", "itemid", "identifier"]),
                  requiredArguments(in: schema).isSubset(of: [identifier])
            else { return nil }
            return ReadCandidate(name: name, identifierArgument: identifier, score: readScore(name))
        }
    }

    private static func isReadOnly(_ tool: [String: Any]) -> Bool {
        (tool["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true
    }

    private static func requiredArguments(in schema: [String: Any]) -> Set<String> {
        Set((schema["required"] as? [String]) ?? [])
    }

    private static func propertyName(
        in properties: [String: Any],
        matching names: [String]
    ) -> String? {
        properties.keys.sorted().first { key in
            names.contains(normalized(key))
        }
    }

    private static func normalized(_ value: String) -> String {
        value.lowercased().filter(\.isLetter)
    }

    private static func isSearchTool(_ name: String) -> Bool {
        let value = normalized(name)
        let forbidden = ["create", "delete", "remove", "update", "write", "save"]
        return value.contains("search") && !forbidden.contains(where: value.contains)
    }

    private static func isReadItemTool(_ name: String) -> Bool {
        let value = normalized(name)
        let forbidden = ["create", "delete", "remove", "update", "write", "save"]
        return value.contains("read") && value.contains("item") && !forbidden.contains(where: value.contains)
    }

    private static func preferredTool<T: ScoredCandidate>(_ lhs: T, _ rhs: T) -> Bool {
        lhs.score == rhs.score ? lhs.name < rhs.name : lhs.score > rhs.score
    }

    private static func searchScore(_ name: String) -> Int {
        let value = normalized(name)
        if value == "search" { return 100 }
        if value.contains("clipboard") || value.contains("history") { return 80 }
        return 60
    }

    private static func readScore(_ name: String) -> Int {
        normalized(name) == "readitem" ? 100 : 60
    }
}

enum PasteMCPDateFormatter {
    static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

private protocol ScoredCandidate {
    var name: String { get }
    var score: Int { get }
}

private struct SearchCandidate: ScoredCandidate {
    var name: String
    var dateFromArgument: String
    var dateToArgument: String
    var limitArgument: String
    var pinboardIdentifierArgument: String?
    var pageLimit: Int
    var score: Int
}

private struct ReadCandidate: ScoredCandidate {
    var name: String
    var identifierArgument: String
    var score: Int
}
