import Foundation
import LicenseCore

enum InstalledReleaseIdentity: Equatable, Sendable {
    case notApplicable
    case invalidMetadata
    case direct(build: Int, publishedAt: Date)

    static func current(
        configuration: CommercialConfiguration,
        bundle: Bundle = .main
    ) -> InstalledReleaseIdentity {
        guard configuration.enforcesCommerce,
              configuration.flavor == .direct,
              bundle.bundleURL.pathExtension.lowercased() == "app"
        else { return .notApplicable }

        let rawBuild: String? = if let value = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
            value
        } else if let value = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? NSNumber {
            value.stringValue
        } else {
            nil
        }
        guard let rawBuild,
              rawBuild == rawBuild.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawBuild.isEmpty,
              rawBuild.allSatisfy(\.isNumber),
              let build = Int(rawBuild),
              build > 0,
              let rawPublishedAt = bundle.object(
                forInfoDictionaryKey: "DisplayPilotReleasePublishedAt"
              ) as? String,
              let publishedAt = LicenseDate.parse(rawPublishedAt),
              LicenseDate.format(publishedAt) == rawPublishedAt
        else { return .invalidMetadata }
        return .direct(build: build, publishedAt: publishedAt)
    }
}

enum InstalledReleaseAccessState: Equatable, Sendable {
    case unrestricted
    case authorized(build: Int)
    case requiresEligibleReceipt(build: Int, publishedAt: Date)
    case invalidMetadata

    var permitsRuntime: Bool {
        switch self {
        case .unrestricted, .authorized: true
        case .requiresEligibleReceipt, .invalidMetadata: false
        }
    }

    var requiresNewLicense: Bool {
        if case .requiresEligibleReceipt = self { return true }
        return false
    }
}

enum InstalledReleasePolicy {
    static func initialAccess(
        identity: InstalledReleaseIdentity,
        secureStore: any SecureSettingsStoring
    ) -> InstalledReleaseAccessState {
        switch identity {
        case .notApplicable:
            return .unrestricted
        case .invalidMetadata:
            return .invalidMetadata
        case .direct(let build, let publishedAt):
            let authorizedBuild = storedAuthorizedBuild(in: secureStore)
            return authorizedBuild >= build
                ? .authorized(build: build)
                : .requiresEligibleReceipt(build: build, publishedAt: publishedAt)
        }
    }

    static func authorize(
        identity: InstalledReleaseIdentity,
        access: InstalledReleaseAccessState,
        for validatedReceipt: ValidatedPerpetualReceipt,
        secureStore: any SecureSettingsStoring
    ) throws -> InstalledReleaseAccessState {
        guard !access.permitsRuntime else { return access }
        guard validatedReceipt.receipt.status == .active else { return access }
        guard case .direct(let build, let publishedAt) = identity else { return access }
        guard publishedAt <= validatedReceipt.updateEligibleUntil else { return access }
        return try persistAuthorization(build: build, secureStore: secureStore)
    }

    static func authorize(
        exactRelease session: ValidatedUpdateSession,
        secureStore: any SecureSettingsStoring
    ) throws {
        guard session.token.target == .mac else { return }
        _ = try persistAuthorization(build: session.token.releaseBuild, secureStore: secureStore)
    }

    static func authorize(
        identity: InstalledReleaseIdentity,
        access: InstalledReleaseAccessState,
        for validatedReceipt: ValidatedTrialReceipt,
        at date: Date,
        secureStore: any SecureSettingsStoring
    ) throws -> InstalledReleaseAccessState {
        guard !access.permitsRuntime else { return access }
        guard validatedReceipt.isActive(at: date) else { return access }
        guard case .direct(let build, _) = identity else { return access }
        return try persistAuthorization(build: build, secureStore: secureStore)
    }

    private static func persistAuthorization(
        build: Int,
        secureStore: any SecureSettingsStoring
    ) throws -> InstalledReleaseAccessState {
        let highestBuild = max(build, storedAuthorizedBuild(in: secureStore))
        try secureStore.setString(String(highestBuild), for: .commercialHighestAuthorizedBuild)
        return .authorized(build: build)
    }

    private static func storedAuthorizedBuild(in secureStore: any SecureSettingsStoring) -> Int {
        guard let raw = try? secureStore.string(for: .commercialHighestAuthorizedBuild),
              raw == raw.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.allSatisfy(\.isNumber),
              let build = Int(raw),
              build > 0
        else { return 0 }
        return build
    }
}
