import Foundation

struct ClipboardShelfSemanticPreviewResolver: Sendable {
    func resolve(
        kind: ClipboardItemKind,
        classifications: Set<ClipboardClassification>,
        text: String
    ) -> ClipboardShelfPreviewStyle {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hex = normalizedHexColor(trimmed), kind == .color || looksLikeExplicitColor(trimmed) {
            return .color(hex: hex)
        }
        if looksLikeJSON(trimmed) {
            return .json
        }
        if looksLikeCode(trimmed) {
            return .code(language: language(in: trimmed))
        }
        if kind == .link || classifications.contains(.link), let url = URL(string: trimmed) {
            return .link(host: url.host?.replacingOccurrences(of: "www.", with: ""))
        }
        if kind == .files || looksLikeFilePath(trimmed) {
            return .file(name: fileName(in: trimmed))
        }
        return .plain
    }

    func normalizedHexColor(_ value: String) -> String? {
        var hex = value.uppercased()
        if hex.hasPrefix("0X") { hex = "#" + hex.dropFirst(2) }
        guard hex.hasPrefix("#") else { return nil }
        let digits = String(hex.dropFirst())
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 || digits.count == 4 {
            return "#" + digits.map { "\($0)\($0)" }.joined()
        }
        return "#" + digits
    }

    private func looksLikeExplicitColor(_ value: String) -> Bool {
        value.hasPrefix("#") || value.uppercased().hasPrefix("0X")
    }

    private func looksLikeJSON(_ value: String) -> Bool {
        guard value.first == "{" || value.first == "[", let data = value.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) != nil
    }

    private func looksLikeCode(_ value: String) -> Bool {
        guard value.count >= 4 else { return false }
        let lowercased = value.lowercased()
        if lowercased.hasPrefix("```") || lowercased.hasPrefix("<?php") || lowercased.hasPrefix("#!/") {
            return true
        }
        if looksLikeSQL(lowercased) || looksLikeShellCommand(lowercased) { return true }
        if value.contains("=>") || value.contains("();") { return true }
        if value.contains("\n"), value.contains("{"), value.contains("}") { return true }
        let declaration = #"(?m)^\s*(import|func|class|struct|enum|protocol|extension|const|let|var)\s+[A-Za-z_$][A-Za-z0-9_$.:<>]*"#
        return value.range(of: declaration, options: .regularExpression) != nil &&
            (value.contains("\n") || value.contains("=") || value.contains("(") || value.contains("{"))
    }

    private func language(in value: String) -> String? {
        let lowercased = value.lowercased()
        if lowercased.contains("<?php") { return "PHP" }
        if lowercased.hasPrefix("#!/") || lowercased.contains("#!/bin/") || looksLikeShellCommand(lowercased) {
            return "Shell"
        }
        if lowercased.contains("import swiftui") || lowercased.contains("func ") { return "Swift" }
        if lowercased.contains("const ") || lowercased.contains("=>") { return "JavaScript" }
        if lowercased.hasPrefix("select ") || lowercased.contains("\nselect ") { return "SQL" }
        if lowercased.contains("<html") || lowercased.contains("<div") { return "HTML" }
        return nil
    }

    private func looksLikeSQL(_ value: String) -> Bool {
        let startsWithStatement = ["select ", "insert ", "update ", "delete ", "create ", "alter "]
            .contains(where: value.hasPrefix)
        guard startsWithStatement else { return false }
        return [" from ", " into ", " set ", " table ", " values "]
            .contains(where: value.contains)
    }

    private func looksLikeShellCommand(_ value: String) -> Bool {
        guard !value.contains(". "), !value.contains("? ") else { return false }
        let command = value.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        let executable = command.split(separator: "/").last.map(String.init) ?? command
        return [
            "brew", "cd", "composer", "curl", "docker", "git", "ls", "mkdir", "npm", "php",
            "pnpm", "rm", "ssh", "swift", "xcodebuild", "xcrun", "yarn"
        ].contains(executable)
    }

    private func looksLikeFilePath(_ value: String) -> Bool {
        guard !value.contains("\n"), !value.contains("://") else { return false }
        return value.hasPrefix("/") || value.hasPrefix("~/")
    }

    private func fileName(in value: String) -> String {
        let firstPath = value.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? value
        let name = URL(fileURLWithPath: firstPath).lastPathComponent
        return name.isEmpty ? firstPath : name
    }
}
