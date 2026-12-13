import Foundation

protocol ReleaseReadinessChecking: Sendable {
    func makeSummary() -> DiagnosticsReleaseSummary
}

struct ReleaseReadinessService: ReleaseReadinessChecking {
    let processRunner: ProcessRunning
    let bundleURL: URL
    let environment: [String: String]

    init(
        processRunner: ProcessRunning = ProcessRunner(),
        bundleURL: URL = Bundle.main.bundleURL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        distributionProfile: DistributionProfile = .current
    ) {
        self.processRunner = processRunner
        self.bundleURL = bundleURL
        self.environment = distributionProfile.allowsRuntimeOverrides ? environment : [:]
    }

    func makeSummary() -> DiagnosticsReleaseSummary {
        let codesignDetails = codesignDetails(for: bundleURL)
        let signingKind = Self.signingKind(from: codesignDetails)
        let hardenedRuntime = Self.hardenedRuntimeState(from: codesignDetails)
        let teamIdentifier = Self.teamIdentifier(from: codesignDetails)
        let gatekeeper = gatekeeperState(for: bundleURL)
        let preflight = distributionPreflight()
        var blockingReasons: [String] = []

        if signingKind != "developerIDApplication" {
            blockingReasons.append("Developer ID Application signing missing")
        }
        if hardenedRuntime != "enabled" {
            blockingReasons.append("Hardened Runtime missing")
        }
        if gatekeeper != "accepted" {
            blockingReasons.append("Gatekeeper acceptance missing")
        }

        return DiagnosticsReleaseSummary(
            bundleLocation: Self.bundleLocation(for: bundleURL.path),
            signingKind: signingKind,
            teamIdentifier: teamIdentifier,
            hardenedRuntime: hardenedRuntime,
            gatekeeper: gatekeeper,
            developerIDApplicationIdentity: preflight.developerIDApplicationIdentity,
            developerIDCertificateAuthority: preflight.developerIDCertificateAuthority,
            notarizationCredentials: preflight.notarizationCredentials,
            distributionPreflightReady: preflight.blockingReasons.isEmpty,
            preflightBlockingReasons: preflight.blockingReasons,
            distributionReady: blockingReasons.isEmpty,
            blockingReasons: blockingReasons
        )
    }

    static func encodeSummary(_ summary: DiagnosticsReleaseSummary) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(summary)
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
