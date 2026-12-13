import Foundation

extension DiagnosticsReleaseSummaryPresenter {
    var signingKindTitle: String {
        switch summary.signingKind {
        case "developerIDApplication":
            L10n.string("diagnostics.release.signing.developerID", "Developer ID")
        case "appleDevelopment":
            L10n.string("diagnostics.release.signing.appleDevelopment", "Apple Development")
        case "appleDistribution":
            L10n.string("diagnostics.release.signing.appleDistribution", "Apple Distribution")
        case "adHoc":
            L10n.string("diagnostics.release.signing.adHoc", "Ad hoc")
        case "unsigned":
            L10n.string("diagnostics.release.signing.unsigned", "Nicht signiert")
        default:
            L10n.string("common.unknown", "Unbekannt")
        }
    }

    var gatekeeperTitle: String {
        switch summary.gatekeeper {
        case "accepted":
            L10n.string("diagnostics.release.gatekeeper.accepted", "akzeptiert")
        case "rejected":
            L10n.string("diagnostics.release.gatekeeper.rejected", "abgelehnt")
        case "missing":
            L10n.string("diagnostics.release.gatekeeper.missing", "nicht installiert")
        default:
            L10n.string("common.unknown", "Unbekannt")
        }
    }

    var runtimeTitle: String {
        switch summary.hardenedRuntime {
        case "enabled":
            L10n.string("diagnostics.release.runtime.enabled", "aktiv")
        case "missing":
            L10n.string("diagnostics.release.runtime.missing", "fehlt")
        default:
            L10n.string("common.unknown", "Unbekannt")
        }
    }

    var bundleLocationTitle: String {
        switch summary.bundleLocation {
        case "applications", "applicationsOther":
            L10n.string("diagnostics.release.location.applications", "/Applications")
        case "localDist":
            L10n.string("diagnostics.release.location.localDist", "lokaler Build")
        case "swiftPMBuild":
            L10n.string("diagnostics.release.location.swiftPMBuild", "SwiftPM")
        case "appBundle":
            L10n.string("diagnostics.release.location.appBundle", "App-Bundle")
        default:
            L10n.string("common.unknown", "Unbekannt")
        }
    }

    func blockerTitle(_ value: String) -> String {
        switch value {
        case "Developer ID Application identity missing":
            L10n.string("diagnostics.release.blocker.developerIDIdentity", "Developer-ID-Identity fehlt")
        case "Notarization credentials missing":
            L10n.string("diagnostics.release.blocker.notaryCredentials", "Notary-Credentials fehlen")
        case "Developer ID Application signing missing":
            L10n.string("diagnostics.release.blocker.developerID", "Developer-ID-Signatur fehlt")
        case "Hardened Runtime missing":
            L10n.string("diagnostics.release.blocker.runtime", "Hardened Runtime fehlt")
        case "Gatekeeper acceptance missing":
            L10n.string("diagnostics.release.blocker.gatekeeper", "Gatekeeper akzeptiert die App nicht")
        default:
            value
        }
    }

    func preflightStateTitle(
        _ value: String?,
        availableKey: String,
        availableFallback: String,
        missingKey: String,
        missingFallback: String
    ) -> String {
        switch value {
        case "available", "configured", "installed":
            L10n.string(availableKey, availableFallback)
        case "missing":
            L10n.string(missingKey, missingFallback)
        default:
            L10n.string("common.unknown", "Unbekannt")
        }
    }
}
