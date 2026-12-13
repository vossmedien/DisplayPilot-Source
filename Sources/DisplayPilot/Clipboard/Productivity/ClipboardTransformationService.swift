import Foundation

actor ClipboardTransformationService: ClipboardTransforming {
    private static let maximumOutputBytes = 20 * 1_024 * 1_024
    private let textExtractor: any ClipboardPlainTextExtracting

    init(textExtractor: any ClipboardPlainTextExtracting = ClipboardPlainTextExtractor()) {
        self.textExtractor = textExtractor
    }

    func transform(
        _ items: [ClipboardItem],
        using operation: ClipboardTransformationOperation
    ) async throws -> ClipboardItem {
        let sourceItems = Array(items.prefix(100))
        var texts: [String] = []
        texts.reserveCapacity(sourceItems.count)
        for item in sourceItems {
            if let text = await textExtractor.text(from: item) { texts.append(text) }
        }
        guard !texts.isEmpty else { throw ClipboardTransformationError.noText }

        let output: String
        var classifications: Set<ClipboardClassification> = [.text]
        switch operation {
        case .plainText:
            output = texts.joined(separator: "\n")
        case .trim:
            output = texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        case .uppercase:
            output = texts.joined(separator: "\n").uppercased(with: .current)
        case .lowercase:
            output = texts.joined(separator: "\n").lowercased(with: .current)
        case .prettyJSON:
            output = try json(texts.joined(separator: "\n"), pretty: true)
            classifications.insert(.json)
        case .minifiedJSON:
            output = try json(texts.joined(separator: "\n"), pretty: false)
            classifications.insert(.json)
        case .markdownLink:
            output = try markdownLink(from: texts, items: sourceItems)
        case .urlEncode:
            output = try urlEncoded(texts.joined(separator: "\n"))
        case .cleanURL(let excludedDomains):
            let source = texts.joined(separator: "\n")
            let result = ClipboardURLSanitizer().sanitize(source, excludedDomains: excludedDomains)
            guard result.status != .invalid else { throw ClipboardTransformationError.missingURL }
            output = result.cleaned
        case .join(let separator):
            output = texts.joined(separator: String(separator.prefix(1_000)))
        case .cleanWhitespace:
            output = cleanWhitespace(texts.joined(separator: "\n"))
        case .listToCSV:
            output = try delimitedTable(texts.joined(separator: "\n"), separator: ",")
        case .listToTSV, .ocrTableToTSV:
            output = try delimitedTable(texts.joined(separator: "\n"), separator: "\t")
        case .codeBlock(let requestedLanguage):
            output = codeBlock(texts.joined(separator: "\n"), requestedLanguage: requestedLanguage)
        }

        guard output.utf8.count <= Self.maximumOutputBytes else {
            throw ClipboardTransformationError.outputTooLarge
        }
        return makeItem(text: output, classifications: classifications)
    }

    private func json(_ text: String, pretty: Bool) throws -> String {
        guard let data = text.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        else { throw ClipboardTransformationError.invalidJSON }
        var options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]
        if pretty { options.insert(.prettyPrinted) }
        let encoded = try JSONSerialization.data(withJSONObject: value, options: options)
        guard let result = String(data: encoded, encoding: .utf8) else {
            throw ClipboardTransformationError.invalidJSON
        }
        return result
    }

    private func markdownLink(from texts: [String], items: [ClipboardItem]) throws -> String {
        let candidates = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let urlText = candidates.first(where: isWebURL) else {
            throw ClipboardTransformationError.missingURL
        }
        let labelCandidate = candidates.first { $0 != urlText && !$0.isEmpty }
        let fallbackLabel = URL(string: urlText)?.host ?? items.first?.title ?? urlText
        let label = escapeMarkdownLabel(labelCandidate ?? fallbackLabel)
        return "[\(label)](\(urlText))"
    }

    private func isWebURL(_ value: String) -> Bool {
        guard !value.contains(where: \.isWhitespace),
              let url = URL(string: value),
              let scheme = url.scheme?.lowercased()
        else { return false }
        return ["http", "https"].contains(scheme)
    }

    private func escapeMarkdownLabel(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
    }

    private func urlEncoded(_ text: String) throws -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let result = text.addingPercentEncoding(withAllowedCharacters: allowed) else {
            throw ClipboardTransformationError.noText
        }
        return result
    }

    private func cleanWhitespace(_ text: String) -> String {
        text
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline })
            .map { line in
                line
                    .split(whereSeparator: { $0.isWhitespace })
                    .joined(separator: " ")
            }
            .joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func delimitedTable(_ text: String, separator: Character) throws -> String {
        let rows = text
            .split(whereSeparator: { $0.isNewline })
            .map { row in tableCells(in: String(row)) }
            .filter { !$0.isEmpty }
            .filter { !isMarkdownTableSeparator($0) }
        guard !rows.isEmpty else { throw ClipboardTransformationError.invalidTable }
        return rows.map { cells in
            cells.map { separator == "," ? csvField($0) : tsvField($0) }
                .joined(separator: String(separator))
        }.joined(separator: "\n")
    }

    private func tableCells(in row: String) -> [String] {
        if row.contains("\t") {
            return row.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        }
        if row.contains("|") {
            return row.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        if row.range(of: #"\s{2,}"#, options: .regularExpression) != nil {
            guard let separator = try? NSRegularExpression(pattern: #"\s{2,}"#) else {
                return [row]
            }
            return row.components(separatedBy: separator)
        }
        let trimmed = row.trimmingCharacters(in: .whitespaces)
        let markerPattern = #"^(?:[-*•]|\d+[.)])\s+"#
        let item = trimmed.replacingOccurrences(of: markerPattern, with: "", options: .regularExpression)
        return item.isEmpty ? [] : [item]
    }

    private func isMarkdownTableSeparator(_ cells: [String]) -> Bool {
        guard cells.count >= 2 else { return false }
        return cells.allSatisfy { cell in
            cell.trimmingCharacters(in: .whitespaces)
                .range(of: #"^:?-{3,}:?$"#, options: .regularExpression) != nil
        }
    }

    private func csvField(_ value: String) -> String {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.contains(",") || cleaned.contains("\"") || cleaned.contains("\n") else { return cleaned }
        return "\"\(cleaned.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private func tsvField(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    private func codeBlock(_ text: String, requestedLanguage: String?) -> String {
        let language = String(
            requestedLanguage?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32) ?? ""
        )
        var fence = "```"
        while text.contains(fence) { fence.append("`") }
        return "\(fence)\(language)\n\(text)\n\(fence)"
    }

    private func makeItem(
        text: String,
        classifications: Set<ClipboardClassification>
    ) -> ClipboardItem {
        let now = Date()
        let title = text.split(whereSeparator: \.isNewline).first.map(String.init)
        return ClipboardItem(
            kind: .text,
            representations: [ClipboardRepresentation(
                typeIdentifier: "public.utf8-plain-text",
                kind: .plainText,
                data: Data(text.utf8)
            )],
            source: ClipboardSource(
                bundleIdentifier: Bundle.main.bundleIdentifier,
                applicationName: "DisplayPilot",
                deviceIdentifier: "local",
                workspaceIdentifier: nil,
                projectIdentifier: nil,
                confidence: .exact
            ),
            occurredAt: now,
            observedAt: now,
            sequence: 0,
            title: title.map { String($0.prefix(160)) },
            classifications: classifications
        )
    }
}

private extension String {
    func components(separatedBy expression: NSRegularExpression) -> [String] {
        let range = NSRange(startIndex..<endIndex, in: self)
        var result: [String] = []
        var start = startIndex
        for match in expression.matches(in: self, range: range) {
            guard let matchRange = Range(match.range, in: self) else { continue }
            result.append(String(self[start..<matchRange.lowerBound]))
            start = matchRange.upperBound
        }
        result.append(String(self[start...]))
        return result
    }
}
