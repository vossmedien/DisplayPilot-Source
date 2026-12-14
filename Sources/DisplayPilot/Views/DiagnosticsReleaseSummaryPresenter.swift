import Foundation

struct DiagnosticsReleaseSummaryPresenter {
    let summary: DiagnosticsReleaseSummary

    var statusTitle: String {
        summary.distributionReady
            ? L10n.string("diagnostics.release.ready", "weitergabebereit")
            : L10n.string("diagnostics.release.localOnly", "nur lokal")
    }

    var blockerSummary: String {
        L10n.format(
            "diagnostics.release.blockers",
            "Blocker: %@",
            summary.blockingReasons.map(blockerTitle).joined(separator: " · ")
        )
    }

    var nextStepMessage: String {
        let blocker = summary.preflightBlockingReasons?.first ?? summary.blockingReasons.first ?? ""
        switch blocker {
        case "Developer ID Application identity missing", "Developer ID Application signing missing":
            return L10n.string(
                "diagnostics.release.nextStep.developerID",
                "Developer-ID-Application-Zertifikat mit Private Key in die Login-Keychain importieren oder in Xcode für Team XXXXXXXXXX erstellen."
            )
        case "Notarization credentials missing":
            return L10n.string(
                "diagnostics.release.nextStep.notaryCredentials",
                "Notarytool-Credentials als Keychain-Profil speichern oder Apple-ID-Umgebungsvariablen für den Distributionslauf setzen."
            )
        case "Hardened Runtime missing":
            return L10n.string(
                "diagnostics.release.nextStep.runtime",
                "Release erneut über den DisplayPilot-Packager bauen, damit Hardened Runtime gesetzt wird."
            )
        case "Gatekeeper acceptance missing":
            return L10n.string(
                "diagnostics.release.nextStep.gatekeeper",
                "Developer-ID-signierten Build notarizieren, Ticket stapeln und danach den distributable ZIP neu erzeugen."
            )
        default:
            return L10n.string(
                "diagnostics.release.nextStep.generic",
                "Release-Doctor ausführen und die angezeigten Blocker nacheinander beheben."
            )
        }
    }

    var preflightSummary: String {
        let identity = preflightStateTitle(
            summary.developerIDApplicationIdentity,
            availableKey: "diagnostics.release.preflight.identity.available",
            availableFallback: "Developer-ID-Identity verfügbar",
            missingKey: "diagnostics.release.preflight.identity.missing",
            missingFallback: "Developer-ID-Identity fehlt"
        )
        let notary = preflightStateTitle(
            summary.notarizationCredentials,
            availableKey: "diagnostics.release.preflight.notary.configured",
            availableFallback: "Notary-Credentials konfiguriert",
            missingKey: "diagnostics.release.preflight.notary.missing",
            missingFallback: "Notary-Credentials fehlen"
        )
        let authority = preflightStateTitle(
            summary.developerIDCertificateAuthority,
            availableKey: "diagnostics.release.preflight.authority.installed",
            availableFallback: "CA installiert",
            missingKey: "diagnostics.release.preflight.authority.missing",
            missingFallback: "CA fehlt"
        )
        return L10n.format(
            "diagnostics.release.preflight.summary",
            "Setup: %@ · %@ · %@",
            identity,
            notary,
            authority
        )
    }

}
