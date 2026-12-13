import Foundation

enum DistributionFlavor: String, Codable, CaseIterable, Sendable {
    case `internal`
    case qa
    case direct
    case appStore = "appstore"
}

enum DistributionProfileIssue: Error, Equatable, Sendable {
    case appStoreUnsupported
    case bundleFlavorMissing
    case bundleFlavorMismatch(expected: String, actual: String)
    case bundleIdentifierMismatch(expected: String, actual: String?)
}

struct DistributionProfile: Equatable, Sendable {
    static let current: DistributionProfile = {
        let actualBundleIdentifier = Bundle.main.bundleIdentifier
        #if DISPLAYPILOT_DISTRIBUTION_INTERNAL
        let usesIsolatedClipboardQABundle = actualBundleIdentifier ==
            "de.vossmedien.DisplayPilot.internal.clipboardqa" &&
            ProcessInfo.processInfo.arguments.contains(where: {
                $0.hasPrefix("--ui-qa-root=/tmp/displaypilot-ui-qa-") ||
                    $0.hasPrefix("--ui-qa-root=/private/tmp/displaypilot-ui-qa-")
            })
        let verifiedBundleIdentifier = usesIsolatedClipboardQABundle
            ? "de.vossmedien.DisplayPilot.internal"
            : actualBundleIdentifier
        #else
        let verifiedBundleIdentifier = actualBundleIdentifier
        #endif
        return resolve(
            compiledFlavor: compiledFlavor,
            bundleIdentifier: verifiedBundleIdentifier,
            bundledFlavor: Bundle.main.object(
                forInfoDictionaryKey: "DisplayPilotDistributionFlavor"
            ) as? String,
            isApplicationBundle: Bundle.main.bundleURL.pathExtension.lowercased() == "app"
        )
    }()

    let flavor: DistributionFlavor
    let bundleIdentifier: String
    let defaultsSuiteIdentifier: String
    let keychainServiceIdentifier: String
    let updateChannelIdentifier: String
    let cloudKitContainerIdentifier: String
    let issue: DistributionProfileIssue?

    var allowsRuntimeOverrides: Bool { flavor == .internal || flavor == .qa }
    var enforcesCommerce: Bool { flavor == .direct || flavor == .qa || issue != nil }
    var requiresSparkle: Bool { flavor == .direct }
    var isSupported: Bool { flavor != .appStore && issue == nil }

    static func resolve(
        compiledFlavor: DistributionFlavor,
        bundleIdentifier actualBundleIdentifier: String?,
        bundledFlavor: String?,
        isApplicationBundle: Bool
    ) -> DistributionProfile {
        let expectedBundleIdentifier = namespace(for: compiledFlavor)
        var issue: DistributionProfileIssue?
        if compiledFlavor == .appStore {
            issue = .appStoreUnsupported
        } else if isApplicationBundle {
            if let bundledFlavor {
                let normalized = bundledFlavor.lowercased()
                if normalized != compiledFlavor.rawValue {
                    issue = .bundleFlavorMismatch(expected: compiledFlavor.rawValue, actual: normalized)
                }
            } else {
                issue = .bundleFlavorMissing
            }
            if issue == nil, actualBundleIdentifier != expectedBundleIdentifier {
                issue = .bundleIdentifierMismatch(
                    expected: expectedBundleIdentifier,
                    actual: actualBundleIdentifier
                )
            }
        }
        return DistributionProfile(
            flavor: compiledFlavor,
            bundleIdentifier: expectedBundleIdentifier,
            defaultsSuiteIdentifier: expectedBundleIdentifier,
            keychainServiceIdentifier: "\(expectedBundleIdentifier).secure-settings",
            updateChannelIdentifier: "\(expectedBundleIdentifier).updates",
            cloudKitContainerIdentifier: "iCloud.\(expectedBundleIdentifier)",
            issue: issue
        )
    }

    static var compiledFlavor: DistributionFlavor {
        #if DISPLAYPILOT_DISTRIBUTION_DIRECT
        return .direct
        #elseif DISPLAYPILOT_DISTRIBUTION_QA
        return .qa
        #elseif DISPLAYPILOT_DISTRIBUTION_INTERNAL
        return .internal
        #else
        return .appStore
        #endif
    }

    private static func namespace(for flavor: DistributionFlavor) -> String {
        switch flavor {
        case .direct: "de.vossmedien.DisplayPilot"
        case .qa: "de.vossmedien.DisplayPilot.qa"
        case .internal: "de.vossmedien.DisplayPilot.internal"
        case .appStore: "de.vossmedien.DisplayPilot.appstore"
        }
    }
}

enum DistributionDefaultsFactory {
    static func makeDefault(profile: DistributionProfile = .current) -> UserDefaults {
        UserDefaults(suiteName: profile.defaultsSuiteIdentifier) ?? .standard
    }
}
