import Foundation

/// Source addresses are metadata, not a second channel for storing credentials.
/// Keep ordinary queries and fragment routes so reopening reaches the same page.
enum ClipboardSourceURL {
    static func sanitized(_ value: String?) -> String? {
        guard let value, value.utf8.count <= 8_192,
              !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              var components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = components.host, !host.isEmpty
        else { return nil }
        components.user = nil
        components.password = nil
        let detector = ClipboardSecretDetector()
        if let query = components.queryItems {
            let retained = query.filter {
                !isCredentialParameter($0.name)
                    && !containsSensitiveValue($0.value ?? "", detector: detector)
            }
            if retained != query { components.queryItems = retained.isEmpty ? nil : retained }
        }
        if let fragment = components.fragment,
           containsCredential(in: fragment, detector: detector) {
            components.fragment = nil
        }
        guard let url = components.url,
              !containsCredential(in: components.path, detector: detector)
        else { return nil }
        return url.absoluteString
    }

    static func url(_ value: String?) -> URL? {
        sanitized(value).flatMap(URL.init(string:))
    }

    private static func isCredentialParameter(_ name: String) -> Bool {
        decodedVariants(of: name).contains { candidate in
            let normalized = candidate.lowercased().filter { $0.isLetter || $0.isNumber }
            return ["token", "secret", "password", "passwd", "credential", "signature", "apikey", "accesskey"]
            .contains(where: normalized.contains)
            || ["auth", "authorization", "code", "key", "jwt", "session", "sessionid", "sig",
                "samlresponse", "samlrequest", "state", "csrf", "nonce", "sid", "sessid",
                "awsaccesskeyid", "clientkey", "privatekey"]
                .contains(normalized)
            || normalized.hasPrefix("xamz") || normalized.hasPrefix("xgoog") || normalized.hasPrefix("xms")
        }
    }

    private static func containsCredential(in pathOrFragment: String, detector: ClipboardSecretDetector) -> Bool {
        decodedVariants(of: pathOrFragment).contains { candidate in
            if containsSensitiveValue(candidate, detector: detector) { return true }
            if candidate.split(whereSeparator: { "/?#&=".contains($0) })
                .contains(where: { containsSensitiveValue(String($0), detector: detector) }) { return true }
            return candidate.split(whereSeparator: { "?&".contains($0) }).contains { field in
                guard let separator = field.firstIndex(of: "=") else { return false }
                return isCredentialParameter(String(field[..<separator]))
            }
        }
    }

    private static func containsSensitiveValue(_ value: String, detector: ClipboardSecretDetector) -> Bool {
        decodedVariants(of: value).contains { detector.containsLikelySecret(in: $0) }
    }

    private static func decodedVariants(of value: String) -> [String] {
        var variants = [value]
        for _ in 0..<3 {
            guard let previous = variants.last,
                  let decoded = previous.removingPercentEncoding,
                  decoded != previous else { break }
            variants.append(decoded)
        }
        return variants
    }
}
