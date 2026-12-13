import CryptoKit
import Foundation

struct RuleBasedClipboardProjectResolver: ClipboardProjectResolving {
    func projectContext(bundleIdentifier: String?, windowTitle: String?) -> ClipboardProjectContext? {
        guard let bundleIdentifier = normalized(bundleIdentifier),
              let windowTitle = normalized(windowTitle),
              let projectName = projectName(bundleIdentifier: bundleIdentifier, title: windowTitle)
        else { return nil }
        let canonical = "\(bundleIdentifier.lowercased())|\(projectName.lowercased())"
        let digest = SHA256.hash(data: Data(canonical.utf8))
            .prefix(12)
            .map { String(format: "%02x", $0) }
            .joined()
        return ClipboardProjectContext(identifier: "project-v1:\(digest)", name: projectName)
    }

    private func projectName(bundleIdentifier: String, title: String) -> String? {
        let identifier = bundleIdentifier.lowercased()
        if identifier.hasPrefix("com.jetbrains.") {
            let values = segments(in: title, separators: [" – ", " — "])
            return values.lazy.compactMap(jetBrainsProjectName).first
        }
        if identifier == "com.microsoft.vscode" || identifier == "com.microsoft.vscodeinsiders" {
            var values = segments(in: title, separators: [" — ", " – "])
            if values.last?.localizedCaseInsensitiveContains("Visual Studio Code") == true {
                values.removeLast()
            }
            return values.last.flatMap(normalizedProjectName)
        }
        if identifier == "com.apple.dt.xcode" {
            return segments(in: title, separators: [" — ", " – "])
                .first
                .flatMap(normalizedProjectName)
        }
        return nil
    }

    private func jetBrainsProjectName(_ value: String) -> String? {
        let withoutLocation: String
        if value.hasSuffix("]"), let locationStart = value.range(of: " [", options: .backwards) {
            withoutLocation = String(value[..<locationStart.lowerBound])
        } else {
            withoutLocation = value
        }
        guard !withoutLocation.contains("/"), !withoutLocation.contains("\\") else { return nil }
        return normalizedProjectName(withoutLocation)
    }

    private func segments(in value: String, separators: [String]) -> [String] {
        for separator in separators where value.contains(separator) {
            return value.components(separatedBy: separator).compactMap(normalized)
        }
        return [value]
    }

    private func normalizedProjectName(_ value: String) -> String? {
        guard let value = normalized(value), !looksLikeFileName(value) else { return nil }
        return String(value.prefix(160))
    }

    private func looksLikeFileName(_ value: String) -> Bool {
        let component = URL(fileURLWithPath: value).lastPathComponent
        guard component.contains(".") else { return false }
        let fileExtension = URL(fileURLWithPath: component).pathExtension
        return !fileExtension.isEmpty && fileExtension.count <= 12
    }

    private func normalized(_ value: String?) -> String? {
        let result = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return result.isEmpty ? nil : result
    }
}
