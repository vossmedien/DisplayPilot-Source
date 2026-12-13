import Foundation

struct RecorderExportBuildProvenance: Sendable {
    var appVersion: String
    var appBuild: String
    var sourceCommit: String

    static func current(
        fallbackVersion: String,
        fallbackBuild: String,
        fallbackSourceCommit: String,
        bundle: Bundle = .main
    ) -> RecorderExportBuildProvenance {
        guard let appVersion = bundleValue("CFBundleShortVersionString", in: bundle),
              let appBuild = bundleValue("CFBundleVersion", in: bundle),
              let sourceCommit = bundleValue("DisplayPilotSourceCommit", in: bundle)
        else {
            return RecorderExportBuildProvenance(
                appVersion: fallbackVersion,
                appBuild: fallbackBuild,
                sourceCommit: fallbackSourceCommit
            )
        }
        return RecorderExportBuildProvenance(
            appVersion: appVersion,
            appBuild: appBuild,
            sourceCommit: sourceCommit
        )
    }

    private static func bundleValue(_ key: String, in bundle: Bundle) -> String? {
        let rawValue: String?
        if let value = bundle.object(forInfoDictionaryKey: key) as? String {
            rawValue = value
        } else if let value = bundle.object(forInfoDictionaryKey: key) as? NSNumber {
            rawValue = value.stringValue
        } else {
            rawValue = nil
        }
        guard let rawValue else { return nil }
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rawValue == normalized, !normalized.isEmpty, normalized.count <= 64 else { return nil }
        return normalized
    }
}
