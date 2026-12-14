import Foundation

struct ClipboardSecretDetector: Sendable {
    private static let maximumScannedCharacters = 128 * 1_024
    private static let tokenPatterns = [
        ClipboardSecretPattern(identifier: "aws-access-key", expression: #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#),
        ClipboardSecretPattern(identifier: "github-token", expression: #"\bgh[pousr]_[A-Za-z0-9]{30,}\b"#),
        ClipboardSecretPattern(identifier: "github-fine-grained-token", expression: #"\bgithub_pat_[A-Za-z0-9_]{30,}\b"#),
        ClipboardSecretPattern(identifier: "gitlab-token", expression: #"\b(?:glpat|gloas|gldt|glrt|glrtr|glcbt|glptt|glft|glimt|glagent|glwt|glsoat|glffct)-[A-Za-z0-9_-]{12,}\b"#),
        ClipboardSecretPattern(identifier: "openai-token", expression: #"\bsk-(?:proj-)?[A-Za-z0-9_-]{20,}\b"#),
        ClipboardSecretPattern(identifier: "anthropic-token", expression: #"\bsk-ant-[A-Za-z0-9_-]{20,}\b"#),
        ClipboardSecretPattern(identifier: "brevo-token", expression: #"\bxkeysib-[A-Za-z0-9_-]{20,}\b"#),
        ClipboardSecretPattern(identifier: "mailchimp-token", expression: #"(?i)\b[a-f0-9]{28,40}-us\d{1,3}\b"#),
        ClipboardSecretPattern(identifier: "stripe-secret", expression: #"\b(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}\b"#),
        ClipboardSecretPattern(identifier: "spotify-access-key", expression: #"\bspak_[A-Za-z0-9]{24,}\b"#),
        ClipboardSecretPattern(identifier: "sendgrid-token", expression: #"\bSG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{20,}\b"#),
        ClipboardSecretPattern(identifier: "slack-token", expression: #"\bxox[baprs]-[A-Za-z0-9-]{20,}\b"#),
        ClipboardSecretPattern(identifier: "google-api-key", expression: #"\bAIza[0-9A-Za-z_-]{30,}\b"#),
        ClipboardSecretPattern(identifier: "npm-token", expression: #"\bnpm_[A-Za-z0-9]{20,}\b"#),
        ClipboardSecretPattern(identifier: "pypi-token", expression: #"\bpypi-[A-Za-z0-9_-]{40,}\b"#),
        ClipboardSecretPattern(identifier: "huggingface-token", expression: #"\bhf_[A-Za-z0-9]{20,}\b"#),
        ClipboardSecretPattern(identifier: "digitalocean-token", expression: #"\bdop_v1_[A-Fa-f0-9]{32,}\b"#),
        ClipboardSecretPattern(identifier: "shopify-token", expression: #"\bshp(?:at|ca|pa|ss)_[A-Fa-f0-9]{24,}\b"#),
        ClipboardSecretPattern(identifier: "jwt", expression: #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"#),
        ClipboardSecretPattern(
            identifier: "labeled-credential",
            expression: #"(?i)(?<![A-Za-z0-9])(?:[A-Za-z0-9]+_)*(?:password|passwd|api[_ -]?key|secret[_ -]?key|client[_ -]?secret|token|access[_ -]?token|refresh[_ -]?token|auth[_ -]?token)\b\s*[:=]\s*[\"']?[^\s\"',;&]{6,}"#
        )
    ]
    private static let compiledTokenPatterns = tokenPatterns.compactMap {
        try? NSRegularExpression(pattern: $0.expression)
    }
    private static let softWrappedTokenLineBreak = try? NSRegularExpression(
        pattern: #"(?<=[A-Za-z0-9_-])[ \t]*\r?\n[ \t]*(?=[A-Za-z0-9_-])"#
    )
    private static let webLink = try? NSRegularExpression(
        pattern: #"https?://[^\s<>\"']+"#, options: [.caseInsensitive]
    )
    private static let paymentCard = try? NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_#-])\p{Nd}[\p{Nd} -]*\p{Nd}(?![\p{L}\p{N}_-])"#
    )

    func containsLikelySecret(in text: String) -> Bool {
        let sample = boundedSample(text)
        let lowercase = sample.lowercased()
        if lowercase.contains("-----begin private key-----") ||
            lowercase.contains("-----begin rsa private key-----") ||
            lowercase.contains("-----begin ec private key-----") ||
            lowercase.contains("-----begin openssh private key-----") {
            return true
        }

        let normalized = normalizingSoftWrappedCredentials(in: sample)
        let candidates = normalized == sample ? [sample] : [sample, normalized]
        if candidates.contains(where: matchesKnownSecretPattern) {
            return true
        }
        if candidates.contains(where: containsStandaloneOpaqueCredential) { return true }
        return containsPaymentCardNumberOutsideLinks(in: sample)
    }

    private func containsPaymentCardNumberOutsideLinks(in text: String) -> Bool {
        guard let link = Self.webLink else { return containsPaymentCardNumber(in: text) }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = link.matches(in: text, range: range)
        for match in matches {
            guard let urlRange = Range(match.range, in: text),
                  let components = URLComponents(string: String(text[urlRange])) else { continue }
            for parameter in components.queryItems ?? [] {
                let key = parameter.name.lowercased().replacingOccurrences(of: "-", with: "_")
                if ["card", "card_number", "credit_card", "cc_number", "pan"].contains(key),
                   let value = parameter.value, containsPaymentCardNumber(in: value) {
                    return true
                }
            }
        }
        let withoutLinks = link.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        return containsPaymentCardNumber(in: withoutLinks)
    }

    private func matchesKnownSecretPattern(in value: String) -> Bool {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return Self.compiledTokenPatterns.contains {
            $0.firstMatch(in: value, range: range) != nil
        }
    }

    private func normalizingSoftWrappedCredentials(in value: String) -> String {
        guard let expression = Self.softWrappedTokenLineBreak else { return value }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return expression.stringByReplacingMatches(in: value, range: range, withTemplate: "")
    }

    private func boundedSample(_ text: String) -> String {
        guard text.count > Self.maximumScannedCharacters else { return text }
        let half = Self.maximumScannedCharacters / 2
        return String(text.prefix(half)) + "\n" + String(text.suffix(half))
    }

    private func containsPaymentCardNumber(in text: String) -> Bool {
        // A checksum is meaningful only for a complete number, not the digit
        // suffix of a crash-report hex address or an HTML/other identifier.
        guard let expression = Self.paymentCard else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in expression.matches(in: text, range: range) {
            guard let candidate = Range(match.range, in: text) else { continue }
            let digits = text[candidate].compactMap(\.wholeNumberValue)
            guard (13...19).contains(digits.count) else { continue }
            if passesLuhn(digits) { return true }
        }
        return false
    }

    private func containsStandaloneOpaqueCredential(in text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (24...256).contains(value.count),
              value.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
        else {
            return false
        }
        let isHex = value.allSatisfy { $0.isHexDigit }
        if (value.count == 32 || value.count == 64), isHex {
            return shannonEntropy(of: value) >= 3.25
        }
        guard value.contains(where: { $0.isLowercase }),
              value.contains(where: { $0.isUppercase }),
              value.contains(where: { $0.isNumber })
        else {
            return false
        }
        return shannonEntropy(of: value) >= 4
    }

    private func shannonEntropy(of value: String) -> Double {
        let counts = Dictionary(grouping: value, by: { $0 }).mapValues(\.count)
        let length = Double(value.count)
        return counts.values.reduce(0) { entropy, count in
            let probability = Double(count) / length
            return entropy - probability * log2(probability)
        }
    }

    private func passesLuhn(_ digits: [Int]) -> Bool {
        let sum = digits.reversed().enumerated().reduce(0) { partial, pair in
            var digit = pair.element
            if pair.offset.isMultiple(of: 2) == false {
                digit *= 2
                if digit > 9 { digit -= 9 }
            }
            return partial + digit
        }
        return sum > 0 && sum.isMultiple(of: 10)
    }
}

private struct ClipboardSecretPattern: Sendable {
    let identifier: String
    let expression: String
}
