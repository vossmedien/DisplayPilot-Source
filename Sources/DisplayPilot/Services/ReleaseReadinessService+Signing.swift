import Foundation

extension ReleaseReadinessService {
    static func signingKind(from codesignDetails: String) -> String {
        if codesignDetails.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "unknown"
        }
        if codesignDetails.contains("Authority=Developer ID Application:") {
            return "developerIDApplication"
        }
        if codesignDetails.contains("Authority=Apple Development:") {
            return "appleDevelopment"
        }
        if codesignDetails.contains("Authority=Apple Distribution:") {
            return "appleDistribution"
        }
        if codesignDetails.contains("Signature=adhoc") || codesignDetails.contains("Authority=-") {
            return "adHoc"
        }
        if codesignDetails.localizedCaseInsensitiveContains("code object is not signed") {
            return "unsigned"
        }
        return "unknown"
    }

    static func hardenedRuntimeState(from codesignDetails: String) -> String {
        if codesignDetails.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "unknown"
        }
        return codesignDetails.contains("runtime") ? "enabled" : "missing"
    }

    static func teamIdentifier(from codesignDetails: String) -> String {
        for line in codesignDetails.components(separatedBy: .newlines) {
            guard line.hasPrefix("TeamIdentifier=") else {
                continue
            }

            let value = line.replacingOccurrences(of: "TeamIdentifier=", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? "unknown" : value
        }

        return "unknown"
    }
}
