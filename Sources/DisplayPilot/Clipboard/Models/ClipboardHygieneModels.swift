import Foundation

struct ClipboardHygieneSettings: Codable, Equatable, Sendable {
    var isTimedAutoClearEnabled: Bool
    var autoClearDelaySeconds: Double
    var usesSensitiveContentDelay: Bool
    var sensitiveContentDelaySeconds: Double
    var clearsOnSessionLock: Bool
    var clearsOnSleep: Bool
    var automaticallyCleansURLs: Bool
    var cleanURLExcludedDomains: [String]

    init(
        isTimedAutoClearEnabled: Bool = false,
        autoClearDelaySeconds: Double = 120,
        usesSensitiveContentDelay: Bool = true,
        sensitiveContentDelaySeconds: Double = 30,
        clearsOnSessionLock: Bool = false,
        clearsOnSleep: Bool = false,
        automaticallyCleansURLs: Bool = false,
        cleanURLExcludedDomains: [String] = []
    ) {
        self.isTimedAutoClearEnabled = isTimedAutoClearEnabled
        self.autoClearDelaySeconds = autoClearDelaySeconds
        self.usesSensitiveContentDelay = usesSensitiveContentDelay
        self.sensitiveContentDelaySeconds = sensitiveContentDelaySeconds
        self.clearsOnSessionLock = clearsOnSessionLock
        self.clearsOnSleep = clearsOnSleep
        self.automaticallyCleansURLs = automaticallyCleansURLs
        self.cleanURLExcludedDomains = cleanURLExcludedDomains
    }

    var needsPasteboardObservation: Bool {
        isTimedAutoClearEnabled || automaticallyCleansURLs
    }

    var isActive: Bool {
        needsPasteboardObservation || clearsOnSessionLock || clearsOnSleep
    }

    func normalized() -> ClipboardHygieneSettings {
        var value = self
        value.autoClearDelaySeconds = min(max(autoClearDelaySeconds, 15), 86_400)
        value.sensitiveContentDelaySeconds = min(
            max(sensitiveContentDelaySeconds, 5),
            value.autoClearDelaySeconds
        )
        value.cleanURLExcludedDomains = Self.normalizedDomains(cleanURLExcludedDomains)
        return value
    }

    func excludesURLHost(_ host: String) -> Bool {
        let candidate = Self.normalizedDomain(host)
        guard !candidate.isEmpty else { return false }
        return cleanURLExcludedDomains.contains { excluded in
            candidate == excluded || candidate.hasSuffix("." + excluded)
        }
    }

    private static func normalizedDomains(_ domains: [String]) -> [String] {
        Array(Set(domains.map(normalizedDomain).filter { !$0.isEmpty })).sorted()
    }

    private static func normalizedDomain(_ domain: String) -> String {
        var value = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let url = URL(string: value.contains("://") ? value : "https://\(value)"),
           let host = url.host {
            value = host.lowercased()
        }
        while value.hasSuffix(".") { value.removeLast() }
        return value
    }
}

enum ClipboardURLSanitizationStatus: String, Codable, Equatable, Sendable {
    case cleaned
    case unchanged
    case invalid
    case excludedDomain
    case protectedLink
}

struct ClipboardURLSanitizationResult: Equatable, Sendable {
    var ruleVersion: Int
    var original: String
    var cleaned: String
    var removedParameterNames: [String]
    var status: ClipboardURLSanitizationStatus
    var host: String?

    var didChange: Bool { status == .cleaned && original != cleaned }
}

struct ClipboardURLCleanPreview: Equatable, Sendable {
    var result: ClipboardURLSanitizationResult
    var sourceChangeCount: Int?
}
