import Foundation

struct DiagnosticsReleaseSummary: Codable, Equatable, Sendable {
    let bundleLocation: String
    let signingKind: String
    let teamIdentifier: String
    let hardenedRuntime: String
    let gatekeeper: String
    let developerIDApplicationIdentity: String?
    let developerIDCertificateAuthority: String?
    let notarizationCredentials: String?
    let distributionPreflightReady: Bool?
    let preflightBlockingReasons: [String]?
    let distributionReady: Bool
    let blockingReasons: [String]

    init(
        bundleLocation: String,
        signingKind: String,
        teamIdentifier: String,
        hardenedRuntime: String,
        gatekeeper: String,
        developerIDApplicationIdentity: String? = nil,
        developerIDCertificateAuthority: String? = nil,
        notarizationCredentials: String? = nil,
        distributionPreflightReady: Bool? = nil,
        preflightBlockingReasons: [String]? = nil,
        distributionReady: Bool,
        blockingReasons: [String]
    ) {
        self.bundleLocation = bundleLocation
        self.signingKind = signingKind
        self.teamIdentifier = teamIdentifier
        self.hardenedRuntime = hardenedRuntime
        self.gatekeeper = gatekeeper
        self.developerIDApplicationIdentity = developerIDApplicationIdentity
        self.developerIDCertificateAuthority = developerIDCertificateAuthority
        self.notarizationCredentials = notarizationCredentials
        self.distributionPreflightReady = distributionPreflightReady
        self.preflightBlockingReasons = preflightBlockingReasons
        self.distributionReady = distributionReady
        self.blockingReasons = blockingReasons
    }
}
