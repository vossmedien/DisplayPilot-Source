import Foundation

/// Exact native representation of commercial/packages/contracts ReleaseManifest.
public struct ReleaseManifestV2: Codable, Equatable, Sendable {
    public struct ReleaseNotes: Codable, Equatable, Sendable {
        public var de: String
        public var en: String
        public init(de: String, en: String) { self.de = de; self.en = en }
    }

    public struct BundleIdentity: Codable, Equatable, Sendable {
        public var identifier: String
        public var shortVersion: String
        public var build: String
        public init(identifier: String, shortVersion: String, build: String) {
            self.identifier = identifier
            self.shortVersion = shortVersion
            self.build = build
        }
    }

    public struct Provenance: Codable, Equatable, Sendable {
        public var sourceCommit: String?
        public var sourceState: String
        public var sourceTag: String?
        public var developerID: String
        public var notarized: Bool
        public var notarizationSubmissionID: String?

        public init(
            sourceCommit: String?,
            sourceState: String,
            sourceTag: String?,
            developerID: String,
            notarized: Bool,
            notarizationSubmissionID: String?
        ) {
            self.sourceCommit = sourceCommit
            self.sourceState = sourceState
            self.sourceTag = sourceTag
            self.developerID = developerID
            self.notarized = notarized
            self.notarizationSubmissionID = notarizationSubmissionID
        }
    }

    public struct Download: Codable, Equatable, Sendable {
        public var available: Bool
        public var fileName: String
        public var url: String?
        public var sha256: String?
        public var sizeBytes: Int64?
        public var sparkleEdSignature: String?

        public init(
            available: Bool,
            fileName: String,
            url: String?,
            sha256: String?,
            sizeBytes: Int64?,
            sparkleEdSignature: String?
        ) {
            self.available = available
            self.fileName = fileName
            self.url = url
            self.sha256 = sha256
            self.sizeBytes = sizeBytes
            self.sparkleEdSignature = sparkleEdSignature
        }
    }

    public var schemaVersion: Int
    public var channel: String
    public var publicationStatus: String
    public var version: String
    public var build: Int
    public var previousBuild: Int
    public var releaseTag: String
    public var publishedAt: String?
    public var minimumSystemVersion: String
    public var architectures: [String]
    public var releaseNotes: ReleaseNotes
    public var bundle: BundleIdentity
    public var provenance: Provenance
    public var download: Download

    public init(
        schemaVersion: Int = 2,
        channel: String = "direct",
        publicationStatus: String,
        version: String,
        build: Int,
        previousBuild: Int,
        releaseTag: String,
        publishedAt: String?,
        minimumSystemVersion: String,
        architectures: [String],
        releaseNotes: ReleaseNotes,
        bundle: BundleIdentity,
        provenance: Provenance,
        download: Download
    ) {
        self.schemaVersion = schemaVersion
        self.channel = channel
        self.publicationStatus = publicationStatus
        self.version = version
        self.build = build
        self.previousBuild = previousBuild
        self.releaseTag = releaseTag
        self.publishedAt = publishedAt
        self.minimumSystemVersion = minimumSystemVersion
        self.architectures = architectures
        self.releaseNotes = releaseNotes
        self.bundle = bundle
        self.provenance = provenance
        self.download = download
    }
}

public enum ReleaseAuthorization: Equatable, Sendable {
    case eligible
    case requiresNewLicense
    case deniedLicense
    case withheldOrInvalid
}

public enum ReleaseEligibility {
    public static func authorization(
        for release: ReleaseManifestV2,
        receipt: ValidatedPerpetualReceipt
    ) -> ReleaseAuthorization {
        guard receipt.receipt.status == .active else { return .deniedLicense }
        guard isPublishedAndConsistent(release),
              let value = release.publishedAt,
              let publishedAt = LicenseDate.parse(value)
        else { return .withheldOrInvalid }
        return publishedAt <= receipt.updateEligibleUntil ? .eligible : .requiresNewLicense
    }

    public static func latestEligibleRelease(
        in catalog: [ReleaseManifestV2],
        receipt: ValidatedPerpetualReceipt
    ) -> ReleaseManifestV2? {
        guard receipt.receipt.status == .active else { return nil }
        return catalog
            .compactMap { release -> (ReleaseManifestV2, Date)? in
                guard isPublishedAndConsistent(release),
                      let value = release.publishedAt,
                      let date = LicenseDate.parse(value),
                      date <= receipt.updateEligibleUntil
                else { return nil }
                return (release, date)
            }
            .max { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                if lhs.0.build != rhs.0.build { return lhs.0.build < rhs.0.build }
                return lhs.0.releaseTag < rhs.0.releaseTag
            }?.0
    }

    public static func isPublishedAndConsistent(_ release: ReleaseManifestV2) -> Bool {
        guard release.schemaVersion == 2,
              release.channel == "direct",
              release.publicationStatus == "published",
              matches(release.version, pattern: semverPattern),
              release.build > 0,
              release.previousBuild >= 0,
              release.build > release.previousBuild,
              release.releaseTag == "v\(release.version)",
              let publishedAt = release.publishedAt,
              LicenseDate.parse(publishedAt) != nil,
              matches(release.minimumSystemVersion, pattern: #"^\d+\.\d+(?:\.\d+)?$"#),
              !release.architectures.isEmpty,
              release.architectures.allSatisfy({ $0 == "arm64" || $0 == "x86_64" }),
              !release.releaseNotes.de.isEmpty,
              !release.releaseNotes.en.isEmpty,
              release.bundle.identifier == "de.vossmedien.DisplayPilot",
              release.bundle.shortVersion == release.version,
              release.bundle.build == String(release.build),
              release.provenance.sourceState == "clean-commit",
              let sourceCommit = release.provenance.sourceCommit,
              matches(sourceCommit, pattern: #"^[0-9a-f]{40}$"#),
              release.provenance.sourceTag == release.releaseTag,
              matches(
                release.provenance.developerID,
                pattern: #"^Developer ID Application: .+ \([A-Z0-9]{10}\)$"#
              ),
              release.provenance.notarized,
              let submissionID = release.provenance.notarizationSubmissionID,
              UUID(uuidString: submissionID) != nil,
              release.download.available,
              matches(
                release.download.fileName,
                pattern: #"^[A-Za-z0-9][A-Za-z0-9._-]*\.zip$"#
              ),
              let urlValue = release.download.url,
              canonicalDownloadURL(urlValue, fileName: release.download.fileName),
              let sha256 = release.download.sha256,
              matches(sha256, pattern: #"^[0-9a-f]{64}$"#),
              let sizeBytes = release.download.sizeBytes,
              sizeBytes > 0,
              let signature = release.download.sparkleEdSignature,
              isCanonicalSparkleSignature(signature)
        else { return false }
        return true
    }

    private static let semverPattern =
        #"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$"#

    private static func matches(_ value: String, pattern: String) -> Bool {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return expression.firstMatch(in: value, range: range)?.range == range
    }

    private static func canonicalDownloadURL(_ value: String, fileName: String) -> Bool {
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              components.host?.isEmpty == false,
              components.user == nil,
              components.password == nil,
              components.port == nil,
              components.query == nil,
              components.fragment == nil,
              components.path == "/downloads/\(fileName)"
        else { return false }
        return true
    }

    private static func isCanonicalSparkleSignature(_ value: String) -> Bool {
        guard let bytes = Data(base64Encoded: value), bytes.count == 64 else { return false }
        return bytes.base64EncodedString() == value
    }
}
