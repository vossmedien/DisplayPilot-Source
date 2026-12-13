import SwiftUI

struct DiagnosticsReleaseHeaderView: View {
    let presenter: DiagnosticsReleaseSummaryPresenter
    let isDistributionReady: Bool
    let statusColor: Color
    let onCopyStatus: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isDistributionReady ? "checkmark.seal.fill" : "exclamationmark.triangle")
                .foregroundStyle(statusColor)

            Text(L10n.string("diagnostics.release.title", "Weitergabe"))
                .font(.caption.weight(.semibold))

            Text(presenter.statusTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(statusColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.thinMaterial, in: Capsule())

            Spacer()

            Button(action: onCopyStatus) {
                Label(L10n.string("diagnostics.release.copy", "Status kopieren"), systemImage: "doc.on.doc")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help(L10n.string("diagnostics.release.copy.help", "Kopiert den Release-Status als redigiertes JSON."))

            Text(presenter.bundleLocationTitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct DiagnosticsReleaseFieldsView: View {
    let presenter: DiagnosticsReleaseSummaryPresenter

    var body: some View {
        HStack(spacing: 10) {
            DiagnosticsReleaseFieldView(
                title: L10n.string("diagnostics.release.signing", "Signatur"),
                value: presenter.signingKindTitle
            )
            DiagnosticsReleaseFieldView(
                title: L10n.string("diagnostics.release.gatekeeper", "Gatekeeper"),
                value: presenter.gatekeeperTitle
            )
            DiagnosticsReleaseFieldView(
                title: L10n.string("diagnostics.release.runtime", "Runtime"),
                value: presenter.runtimeTitle
            )
        }
    }
}

struct DiagnosticsReleaseFieldView: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DiagnosticsReleasePreflightView: View {
    let isReady: Bool
    let summary: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isReady ? "checkmark.circle" : "wrench.and.screwdriver")
                .font(.caption2)
                .foregroundStyle(isReady ? .green : .orange)

            Text(summary)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct DiagnosticsReleaseBlockersView: View {
    let blockerSummary: String
    let nextStepMessage: String
    let statusColor: Color

    var body: some View {
        Text(blockerSummary)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(L10n.string("diagnostics.release.nextStep", "Nächster Schritt"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(statusColor)

            Text(nextStepMessage)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
