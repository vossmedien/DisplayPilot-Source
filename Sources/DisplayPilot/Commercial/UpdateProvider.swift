import Foundation
import LicenseCore

@MainActor
protocol UpdateProviding: AnyObject {
    var isAvailable: Bool { get }
    func checkForUpdates()
}

@MainActor
final class NoopUpdateProvider: UpdateProviding {
    let isAvailable = false
    func checkForUpdates() {}
}

@MainActor
enum UpdateProviderFactory {
    static func make(
        configuration: CommercialConfiguration,
        commercialStateStore: CommercialStateStore
    ) -> any UpdateProviding {
        guard configuration.distributionProfile.requiresSparkle,
              configuration.isOperational,
              configuration.apiBaseURL != nil
        else { return NoopUpdateProvider() }
        #if canImport(Sparkle)
        return SparkleUpdateProvider(
            configuration: configuration,
            commercialStateStore: commercialStateStore
        )
        #else
        return NoopUpdateProvider()
        #endif
    }
}

enum CommercialUpdateAuthorizationError: LocalizedError, Equatable, Sendable {
    case invalidPath
    case responseMismatch
    case expired
    case releaseMismatch

    var errorDescription: String? {
        switch self {
        case .invalidPath:
            "Der Update-Service hat einen unzulässigen Pfad geliefert."
        case .responseMismatch:
            "Die Update-Autorisierung stimmt nicht mit dem signierten Release überein."
        case .expired:
            "Die Update-Autorisierung ist abgelaufen. Bitte prüfe erneut auf Updates."
        case .releaseMismatch:
            "Der angebotene Release stimmt nicht mit der Update-Autorisierung überein."
        }
    }
}

/// A short-lived bearer kept only in memory and bound to one release, manifest,
/// artifact hash, byte count, appcast item, and exact download request. The
/// server revalidates the same signed bindings before its single artifact
/// stream; Sparkle authenticates the bytes it receives with the release's
/// EdDSA signature. There is deliberately no separate preflight download.
struct CommercialUpdateAuthorization: Sendable {
    let bearerToken: String
    let appcastURL: URL
    let downloadURL: URL
    let releaseVersion: String
    let releaseBuild: Int
    let manifestSHA256: String
    let artifactSHA256: String
    let artifactSizeBytes: Int
    let expiresAt: Date

    init(
        response: CommercialV2UpdateSessionResponse,
        apiBaseURL: URL,
        now: Date
    ) throws {
        let signed = response.updateSession
        guard !signed.token.isEmpty,
              signed.session.target == .mac,
              signed.session.bindingKind == .mac,
              signed.session.scopes == [.appcast, .appDownload],
              response.appcastPath == "/v2/updates/appcast",
              response.downloadPath == signed.session.artifactPath,
              let manifestSHA256 = signed.session.manifestSHA256,
              Self.isLowercaseSHA256(manifestSHA256),
              let artifactSHA256 = signed.session.artifactSHA256,
              Self.isLowercaseSHA256(artifactSHA256),
              let artifactSizeBytes = signed.session.artifactSizeBytes,
              artifactSizeBytes > 0,
              artifactSizeBytes <= 9_007_199_254_740_991
        else { throw CommercialUpdateAuthorizationError.responseMismatch }
        let policy = try CommercialEndpointPolicy(baseURL: apiBaseURL)
        self.appcastURL = try Self.endpoint(response.appcastPath, policy: policy)
        guard let downloadURL = URL(string: signed.session.artifactURL),
              (try? CommercialEndpointPolicy.validateExternalHTTPSURL(downloadURL)) != nil,
              downloadURL.path == response.downloadPath,
              downloadURL.query == nil,
              downloadURL.fragment == nil
        else { throw CommercialUpdateAuthorizationError.invalidPath }
        self.downloadURL = downloadURL
        guard let expiresAt = LicenseDate.parse(signed.session.expiresAt), now < expiresAt else {
            throw CommercialUpdateAuthorizationError.expired
        }
        self.bearerToken = signed.token
        self.releaseVersion = signed.session.releaseVersion
        self.releaseBuild = signed.session.releaseBuild
        self.manifestSHA256 = manifestSHA256
        self.artifactSHA256 = artifactSHA256
        self.artifactSizeBytes = artifactSizeBytes
        self.expiresAt = expiresAt
    }

    func authorizesDownload(_ url: URL?, at date: Date) -> Bool {
        guard date < expiresAt,
              let url,
              var expected = URLComponents(url: downloadURL, resolvingAgainstBaseURL: false),
              var actual = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return false }
        expected.query = nil
        expected.fragment = nil
        actual.query = nil
        actual.fragment = nil
        return expected == actual && url.query == nil && url.fragment == nil
    }

    func authorizesRelease(version: String, build: String, at date: Date) -> Bool {
        date < expiresAt && version == releaseVersion && build == String(releaseBuild)
    }

    func authorizesAppcastItem(
        version: String,
        build: String,
        downloadURL: URL?,
        contentLength: UInt64,
        at date: Date
    ) -> Bool {
        authorizesRelease(version: version, build: build, at: date) &&
            authorizesDownload(downloadURL, at: date) &&
            contentLength == UInt64(artifactSizeBytes)
    }

    private static func endpoint(
        _ absolutePath: String,
        policy: CommercialEndpointPolicy
    ) throws -> URL {
        guard absolutePath.hasPrefix("/"),
              !absolutePath.hasPrefix("//"),
              !absolutePath.contains("?"),
              !absolutePath.contains("#")
        else { throw CommercialUpdateAuthorizationError.invalidPath }
        return try policy.endpoint(path: String(absolutePath.dropFirst()))
    }

    private static func isLowercaseSHA256(_ value: String) -> Bool {
        value.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil
    }
}

#if DISPLAYPILOT_DISTRIBUTION_DIRECT && DISPLAYPILOT_RELEASE_BUILD && !canImport(Sparkle)
#error("A direct release build must link and bundle Sparkle.")
#endif
