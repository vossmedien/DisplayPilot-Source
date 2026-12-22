import AppKit

@MainActor
protocol UpdateProviding: AnyObject {
    func checkForUpdates()
    func cancelForSessionSecurity()
}

enum UpdateAvailabilityPolicy {
    static let releasesURL = URL(string: "https://github.com/vossmedien/DisplayPilot-Source/releases")!

    /// Sparkle needs a signed feed; every other build links to the release page.
    static func usesSparkle(linksSparkle: Bool, feedURL: String?, publicKey: String?) -> Bool {
        guard linksSparkle,
              let feedURL,
              let url = URL(string: feedURL),
              (try? HTTPSEndpointPolicy.validateExternalHTTPSURL(url)) != nil,
              publicKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        else { return false }
        return true
    }
}

/// User-initiated update checks. Nothing starts while the session is locked.
@MainActor
final class UpdateService {
    private let provider: (any UpdateProviding)?
    private let openURL: (URL) -> Void
    private(set) var isSessionSuspended = false

    init(
        provider: (any UpdateProviding)?,
        openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }
    ) {
        self.provider = provider
        self.openURL = openURL
    }

    static func make(
        profile: DistributionProfile = .current,
        bundle: Bundle = .main
    ) -> UpdateService {
        #if canImport(Sparkle)
        if UpdateAvailabilityPolicy.usesSparkle(
            linksSparkle: profile.requiresSparkle && profile.isSupported,
            feedURL: bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
            publicKey: bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        ) {
            return UpdateService(provider: SparkleUpdateProvider())
        }
        #endif
        return UpdateService(provider: nil)
    }

    func checkForUpdates() {
        guard !isSessionSuspended else { return }
        if let provider {
            provider.checkForUpdates()
        } else {
            openURL(UpdateAvailabilityPolicy.releasesURL)
        }
    }

    func beginSessionSecuritySuspension() {
        isSessionSuspended = true
        provider?.cancelForSessionSecurity()
    }

    func resumeAfterSessionSecurity() {
        isSessionSuspended = false
    }
}

#if DISPLAYPILOT_DISTRIBUTION_DIRECT && DISPLAYPILOT_RELEASE_BUILD && !canImport(Sparkle)
#error("A direct release build must link and bundle Sparkle.")
#endif
