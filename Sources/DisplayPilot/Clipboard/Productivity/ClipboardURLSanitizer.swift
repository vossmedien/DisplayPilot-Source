import Foundation

struct ClipboardURLSanitizer: Sendable {
    /// Incremented only when the closed, local sanitization contract changes.
    /// Keeping this stable makes previews and QA evidence attributable without
    /// persisting clipboard contents or introducing a remote rules service.
    static let ruleVersion = 1

    private static let trackingParameterNames: Set<String> = [
        "_ga", "_gl", "adgroupid", "adid", "campaignid", "dclid", "ef_id",
        "fbclid", "gbraid", "gclid", "igshid", "mc_cid", "mc_eid", "msclkid",
        "mkt_tok", "oly_anon_id", "oly_enc_id", "rb_clickid", "referrer",
        "s_cid", "twclid", "vero_conv", "vero_id", "wbraid", "wickedid",
        "yclid"
    ]
    private static let trackingParameterPrefixes = [
        "utm_", "pk_", "mtm_", "matomo_", "hsa_", "vero_"
    ]
    private static let protectedParameterNames: Set<String> = [
        "access_token", "auth", "auth_token", "authorization", "checkout",
        "checkout_token", "code", "credential", "jwt", "oauth_token", "payment",
        "payment_intent", "refresh_token", "samlresponse", "session", "sessionid",
        "session_id", "sig", "signature", "state", "token"
    ]
    private static let protectedParameterPrefixes = [
        "x-amz-", "x-goog-", "x-oss-", "x-ms-", "awsaccesskeyid"
    ]
    private static let protectedPathComponents: Set<String> = [
        "auth", "authorize", "callback", "checkout", "checkouts", "invite",
        "login", "magic-link", "oauth", "pay", "payment", "reset-password",
        "signin", "sign-in", "token", "verify"
    ]

    func sanitize(
        _ input: String,
        excludedDomains: [String] = []
    ) -> ClipboardURLSanitizationResult {
        let original = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty,
              !original.contains(where: { $0.isNewline }),
              let components = URLComponents(string: original),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host?.lowercased(),
              !host.isEmpty
        else {
            return result(original, status: .invalid)
        }

        let normalizedExceptions = ClipboardHygieneSettings(
            cleanURLExcludedDomains: excludedDomains
        ).normalized()
        guard !normalizedExceptions.excludesURLHost(host) else {
            return result(original, status: .excludedDomain, host: host)
        }

        let fragmentStart = original.firstIndex(of: "#")
        let searchableEnd = fragmentStart ?? original.endIndex
        guard let queryStart = original[..<searchableEnd].firstIndex(of: "?") else {
            return result(original, status: .unchanged, host: host)
        }

        let queryValueStart = original.index(after: queryStart)
        let rawQuery = String(original[queryValueStart..<searchableEnd])
        guard !rawQuery.isEmpty else {
            return result(original, status: .unchanged, host: host)
        }

        let fields = rawQuery.split(separator: "&", omittingEmptySubsequences: false).map(String.init)
        let decodedNames = fields.map(parameterName)
        guard !pathLooksProtected(components.path),
              !decodedNames.contains(where: isProtectedParameter)
        else {
            return result(original, status: .protectedLink, host: host)
        }

        var removedNames: [String] = []
        var retainedFields: [String] = []
        for (field, name) in zip(fields, decodedNames) {
            if isTrackingParameter(name) {
                if !name.isEmpty, !removedNames.contains(name) { removedNames.append(name) }
            } else {
                retainedFields.append(field)
            }
        }
        guard !removedNames.isEmpty else {
            return result(original, status: .unchanged, host: host)
        }

        let prefix = String(original[..<queryStart])
        let fragment = fragmentStart.map { String(original[$0...]) } ?? ""
        let cleaned = retainedFields.isEmpty
            ? prefix + fragment
            : prefix + "?" + retainedFields.joined(separator: "&") + fragment
        return ClipboardURLSanitizationResult(
            ruleVersion: Self.ruleVersion,
            original: original,
            cleaned: cleaned,
            removedParameterNames: removedNames.sorted(),
            status: .cleaned,
            host: host
        )
    }

    private func parameterName(_ field: String) -> String {
        let rawName = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init) ?? ""
        return (rawName.removingPercentEncoding ?? rawName)
            .replacingOccurrences(of: "+", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func isTrackingParameter(_ name: String) -> Bool {
        Self.trackingParameterNames.contains(name)
            || Self.trackingParameterPrefixes.contains(where: name.hasPrefix)
    }

    private func isProtectedParameter(_ name: String) -> Bool {
        Self.protectedParameterNames.contains(name)
            || Self.protectedParameterPrefixes.contains(where: name.hasPrefix)
            || name.hasSuffix("_token")
            || name.hasSuffix("_signature")
    }

    private func pathLooksProtected(_ path: String) -> Bool {
        path.split(separator: "/").contains { component in
            let normalized = (String(component).removingPercentEncoding ?? String(component)).lowercased()
            return Self.protectedPathComponents.contains(normalized)
        }
    }

    private func result(
        _ original: String,
        status: ClipboardURLSanitizationStatus,
        host: String? = nil
    ) -> ClipboardURLSanitizationResult {
        ClipboardURLSanitizationResult(
            ruleVersion: Self.ruleVersion,
            original: original,
            cleaned: original,
            removedParameterNames: [],
            status: status,
            host: host
        )
    }
}
