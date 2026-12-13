import SwiftUI

struct DiagnosticsReleaseSummaryView: View {
    let summary: DiagnosticsReleaseSummary
    let onCopyStatus: () -> Void

    init(
        summary: DiagnosticsReleaseSummary,
        onCopyStatus: @escaping () -> Void = {}
    ) {
        self.summary = summary
        self.onCopyStatus = onCopyStatus
    }

    var body: some View {
        let presenter = DiagnosticsReleaseSummaryPresenter(summary: summary)
        let statusColor: Color = summary.distributionReady ? .green : .orange

        VStack(alignment: .leading, spacing: 8) {
            DiagnosticsReleaseHeaderView(
                presenter: presenter,
                isDistributionReady: summary.distributionReady,
                statusColor: statusColor,
                onCopyStatus: onCopyStatus
            )

            DiagnosticsReleaseFieldsView(presenter: presenter)

            if summary.distributionPreflightReady != nil {
                DiagnosticsReleasePreflightView(
                    isReady: summary.distributionPreflightReady == true,
                    summary: presenter.preflightSummary
                )
            }

            if !summary.blockingReasons.isEmpty {
                DiagnosticsReleaseBlockersView(
                    blockerSummary: presenter.blockerSummary,
                    nextStepMessage: presenter.nextStepMessage,
                    statusColor: statusColor
                )
            } else {
                Text(L10n.string("diagnostics.release.readyNote", "Diese App ist Developer-ID-signiert, notarisiert und Gatekeeper-akzeptiert."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
