import Foundation

public enum UpdateTarget: String, Codable, Equatable, Hashable, Sendable {
    case mac
    case hub
}

public enum UpdateScope: String, Codable, Equatable, Hashable, Sendable {
    case appcast
    case appDownload = "app-download"
    case hubManifest = "hub-manifest"
    case hubDownload = "hub-download"
}

/// Short-lived, exact-release bearer contract emitted by the target-specific
/// Mac or Hub update-session endpoint.
public struct UpdateSessionToken: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var sessionType: String
    public var licenseID: String
    public var productID: String
    public var target: UpdateTarget
    public var bindingKind: LicenseBindingType
    public var bindingID: String
    public var scopes: [UpdateScope]
    public var issuedAt: String
    public var expiresAt: String
    public var updateEligibleUntil: String
    public var accessMode: LicenseAccessMode?
    public var releaseVersion: String
    public var releaseBuild: Int
    public var releasePublishedAt: String
    public var artifactPath: String
    public var artifactURL: String
    public var manifestSHA256: String?
    public var artifactSHA256: String?
    public var artifactSizeBytes: Int?
    public var nonce: String

    public init(
        schemaVersion: Int = 2,
        sessionType: String = "update",
        licenseID: String,
        productID: String,
        target: UpdateTarget,
        bindingKind: LicenseBindingType,
        bindingID: String,
        scopes: [UpdateScope],
        issuedAt: String,
        expiresAt: String,
        updateEligibleUntil: String,
        accessMode: LicenseAccessMode? = nil,
        releaseVersion: String,
        releaseBuild: Int,
        releasePublishedAt: String,
        artifactPath: String,
        artifactURL: String,
        manifestSHA256: String? = nil,
        artifactSHA256: String? = nil,
        artifactSizeBytes: Int? = nil,
        nonce: String
    ) {
        self.schemaVersion = schemaVersion
        self.sessionType = sessionType
        self.licenseID = licenseID
        self.productID = productID
        self.target = target
        self.bindingKind = bindingKind
        self.bindingID = bindingID
        self.scopes = scopes
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.updateEligibleUntil = updateEligibleUntil
        self.accessMode = accessMode
        self.releaseVersion = releaseVersion
        self.releaseBuild = releaseBuild
        self.releasePublishedAt = releasePublishedAt
        self.artifactPath = artifactPath
        self.artifactURL = artifactURL
        self.manifestSHA256 = manifestSHA256
        self.artifactSHA256 = artifactSHA256
        self.artifactSizeBytes = artifactSizeBytes
        self.nonce = nonce
    }
}
