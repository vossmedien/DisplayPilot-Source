import Foundation

struct ScreenTextOutputFormatter: Sendable {
    func output(
        lines: [RecognizedScreenTextLine],
        configuration: ScreenTextRecognitionConfiguration
    ) -> String {
        let rows = groupedRows(lines)
        switch configuration.outputFormat {
        case .plainText:
            let separator = configuration.preservesLineBreaks ? "\n" : " "
            return rows.map { $0.map(\.text).joined(separator: " ") }.joined(separator: separator)
        case .markdown:
            return rows.map { row in
                row.map { escapeMarkdown($0.text) }.joined(separator: " ")
            }.joined(separator: configuration.preservesLineBreaks ? "  \n" : " ")
        case .table:
            return markdownTable(rows: rows) ?? rows.map {
                $0.map(\.text).joined(separator: " ")
            }.joined(separator: configuration.preservesLineBreaks ? "\n" : " ")
        }
    }

    func groupedRows(_ lines: [RecognizedScreenTextLine]) -> [[RecognizedScreenTextLine]] {
        let sorted = lines.sorted {
            if abs($0.boundingBox.midY - $1.boundingBox.midY) > 0.012 {
                return $0.boundingBox.midY > $1.boundingBox.midY
            }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }
        var rows: [[RecognizedScreenTextLine]] = []
        for line in sorted {
            if let index = rows.indices.last,
               let reference = rows[index].first,
               abs(reference.boundingBox.midY - line.boundingBox.midY) <= max(reference.boundingBox.height, line.boundingBox.height) * 0.55 {
                rows[index].append(line)
                rows[index].sort { $0.boundingBox.minX < $1.boundingBox.minX }
            } else {
                rows.append([line])
            }
        }
        return rows
    }

    private func markdownTable(rows: [[RecognizedScreenTextLine]]) -> String? {
        guard rows.count >= 2 else { return nil }
        let columnCounts = rows.map(\.count)
        guard let columns = columnCounts.max(), columns >= 2,
              columnCounts.filter({ $0 == columns }).count >= max(2, rows.count - 1)
        else {
            return nil
        }
        let normalized = rows.map { row -> [String] in
            let values = row.map { escapeTableCell($0.text) }
            return values + Array(repeating: "", count: max(columns - values.count, 0))
        }
        let header = "| " + normalized[0].joined(separator: " | ") + " |"
        let separator = "| " + Array(repeating: "---", count: columns).joined(separator: " | ") + " |"
        let body = normalized.dropFirst().map { "| " + $0.joined(separator: " | ") + " |" }
        return ([header, separator] + body).joined(separator: "\n")
    }

    private func escapeMarkdown(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "*", with: "\\*")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private func escapeTableCell(_ value: String) -> String {
        escapeMarkdown(value).replacingOccurrences(of: "|", with: "\\|")
    }
}
