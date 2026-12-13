import Foundation

extension ReleaseReadinessService {
    func distributionPreflight() -> DistributionPreflight {
        let identityState = developerIDApplicationIdentityState()
        let authorityState = developerIDCertificateAuthorityState()
        let notarizationState = notarizationCredentialsState()
        var blockingReasons: [String] = []

        if identityState != "available" {
            blockingReasons.append("Developer ID Application identity missing")
        }
        if notarizationState != "configured" {
            blockingReasons.append("Notarization credentials missing")
        }

        return DistributionPreflight(
            developerIDApplicationIdentity: identityState,
            developerIDCertificateAuthority: authorityState,
            notarizationCredentials: notarizationState,
            blockingReasons: blockingReasons
        )
    }

    private func developerIDApplicationIdentityState() -> String {
        do {
            let result = try processRunner.run(
                executable: "/usr/bin/security",
                arguments: ["find-identity", "-v", "-p", "codesigning"]
            )
            let output = [result.output, result.error].joined(separator: "\n")
            return output.contains("\"Developer ID Application:") ? "available" : "missing"
        } catch {
            return "unknown"
        }
    }

    private func developerIDCertificateAuthorityState() -> String {
        do {
            let result = try processRunner.run(
                executable: "/usr/bin/security",
                arguments: ["find-certificate", "-a", "-c", "Developer ID Certification Authority"]
            )
            return result.succeeded ? "installed" : "missing"
        } catch {
            return "unknown"
        }
    }

    private func notarizationCredentialsState() -> String {
        if environment["DISPLAYPILOT_NOTARY_PROFILE"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return "configured"
        }

        let hasAppleIDCredentials = [
            "DISPLAYPILOT_APPLE_ID",
            "DISPLAYPILOT_TEAM_ID",
            "DISPLAYPILOT_APP_PASSWORD"
        ].allSatisfy { key in
            environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }

        return hasAppleIDCredentials ? "configured" : "missing"
    }
}

struct DistributionPreflight {
    let developerIDApplicationIdentity: String
    let developerIDCertificateAuthority: String
    let notarizationCredentials: String
    let blockingReasons: [String]
}
