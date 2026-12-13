import CryptoKit
import Foundation
import OSLog

enum DisplayPilotLog {
    static let subsystem = "de.vossmedien.DisplayPilot"

    static let app = Logger(subsystem: subsystem, category: "App")
    static let settings = Logger(subsystem: subsystem, category: "Settings")
    static let display = Logger(subsystem: subsystem, category: "DisplayControl")
    static let input = Logger(subsystem: subsystem, category: "InputControl")
    static let windows = Logger(subsystem: subsystem, category: "WindowControl")
    static let automation = Logger(subsystem: subsystem, category: "Automation")
    static let hotKey = Logger(subsystem: subsystem, category: "HotKey")
    static let diagnostics = Logger(subsystem: subsystem, category: "Diagnostics")
    static let performance = Logger(subsystem: subsystem, category: "Performance")
    static let hardware = Logger(subsystem: subsystem, category: "HardwareControl")
    static let clipboard = Logger(subsystem: subsystem, category: "Clipboard")
    static let screenshot = Logger(subsystem: subsystem, category: "Screenshot")
    static let audio = Logger(subsystem: subsystem, category: "Audio")
}

enum PrivacyRedactor {
    private static let processFingerprintKey = SymmetricKey(size: .bits256)

    static func redactedStableIdentifier(_ value: String?) -> String {
        guard let value else {
            return "<empty>"
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "<empty>"
        }

        let digest = HMAC<SHA256>.authenticationCode(
            for: Data(trimmed.utf8),
            using: processFingerprintKey
        )
        let prefix = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "<fingerprint:\(prefix)>"
    }

    static func redactedOptionalStableIdentifier(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            return nil
        }

        return redactedStableIdentifier(trimmed)
    }

    static func redactedSecret(_ value: String?) -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "<empty>"
        }

        return "<redacted:\(value.count)>"
    }

    static func redactedHost(_ value: String?) -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "<empty>"
        }

        return "<configured>"
    }

    static func redactSensitiveText(
        _ text: String,
        host: String? = nil,
        clientKey: String? = nil,
        macAddress: String? = nil
    ) -> String {
        if contains(
            pattern: #"(?i)(?:\bfile://|[\"'](?:~|/)[^\"'\r\n]+[\"']|(?:^|[\s(=])(?:~/|/(?:Applications|Library|System|Users|Volumes|etc|opt|private|tmp|var)/))"#,
            in: text
        ) {
            return "<redacted-sensitive-detail>"
        }

        var redacted = text

        let exactValues: [(String?, String)] = [
            (host, "<redacted-host>"),
            (clientKey, "<redacted-client-key>"),
            (macAddress, "<redacted-mac>")
        ]

        for (value, replacement) in exactValues {
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty else {
                continue
            }
            redacted = redacted.replacingOccurrences(of: trimmed, with: replacement)
        }

        redacted = replace(
            pattern: #"(?i)\b[\w.%+-]+@[\w.-]+\.[a-z]{2,63}\b"#,
            in: redacted,
            with: "<redacted-email>"
        )
        redacted = replace(
            pattern: #"(?i)\b(?:file|https?|wss?)://[^\s\"'<>]+"#,
            in: redacted,
            with: "<redacted-url>"
        )
        redacted = replace(
            pattern: #"(?i)\b(?:authorization|proxy-authorization)\s*:\s*(?:bearer|basic)?\s*[^\s,;}]+"#,
            in: redacted,
            with: "<redacted-authorization>"
        )
        redacted = replace(pattern: #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, in: redacted, with: "<redacted-ip>")
        redacted = replace(pattern: #"\b[0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}\b"#, in: redacted, with: "<redacted-mac>")
        redacted = replace(pattern: #"\b[0-9A-Fa-f]{2}(?:-[0-9A-Fa-f]{2}){5}\b"#, in: redacted, with: "<redacted-mac>")
        redacted = replace(
            pattern: #"(?<![0-9A-Fa-f:])[0-9A-Fa-f]{0,4}(?::[0-9A-Fa-f]{0,4}){2,7}(?![0-9A-Fa-f:])"#,
            in: redacted,
            with: "<redacted-ip>"
        )
        redacted = replace(
            pattern: #"(?i)\b(?:client[-_ ]?key|token|secret|password)\b\s*[:=]\s*["']?[^"',\s}\]]+"#,
            in: redacted,
            with: "<redacted-secret-field>"
        )
        redacted = replace(
            pattern: #"(?i)\b(?:host|hostname|ip[-_ ]?address|ip)\b\s*[:=]\s*["']?[^"',\s}\]]+"#,
            in: redacted,
            with: "<redacted-host-field>"
        )
        redacted = replace(
            pattern: #"(?i)(?:[?&](?:access[-_]?token|api[-_]?key|auth|client[-_]?key|password|secret|token)=)[^&\s\"'<>]+"#,
            in: redacted,
            with: "?<redacted-secret-query>"
        )
        redacted = replace(
            pattern: #"(?i)\b(?:DP-(?:[A-Z0-9]{5}-){3}[A-Z0-9]{5}|DPT-(?:[A-Z0-9]{4}-){3}[A-Z0-9]{4})\b"#,
            in: redacted,
            with: "<redacted-license-code>"
        )
        redacted = replace(
            pattern: #"(?i)\b(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+(?:local|lan|home|internal|test|invalid|localhost|[a-z]{2,63})\b"#,
            in: redacted,
            with: "<redacted-host>"
        )
        redacted = replace(
            pattern: #"(?<![A-Za-z0-9])(?:~|/)(?:[^/\s\"'<>]+/)*[^/\s\"'<>]+"#,
            in: redacted,
            with: "<redacted-path>"
        )
        redacted = replace(
            pattern: #"(?<![A-Za-z0-9])[A-Za-z0-9_-]{32,}(?![A-Za-z0-9])"#,
            in: redacted,
            with: "<redacted-opaque-value>"
        )

        return redacted
    }

    private static func replace(pattern: String, in text: String, with replacement: String) -> String {
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            return text
        }

        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.stringByReplacingMatches(
            in: text,
            range: range,
            withTemplate: replacement
        )
    }

    private static func contains(pattern: String, in text: String) -> Bool {
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            return false
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.firstMatch(in: text, range: range) != nil
    }
}
