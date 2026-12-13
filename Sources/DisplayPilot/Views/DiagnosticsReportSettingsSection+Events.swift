import SwiftUI

extension DiagnosticsReportSettingsSection {
    var recentEventsSection: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(recentEvents.suffix(8).enumerated()), id: \.offset) { _, event in
                    DiagnosticsEventRow(event: event)
                }
            }
            .padding(.top, 6)
        } label: {
            HStack(spacing: 6) {
                Label(L10n.string("diagnostics.events.title", "Letzte Ereignisse"), systemImage: "list.bullet.rectangle")
                    .font(.caption.weight(.medium))

                Text(L10n.plural(
                    "diagnostics.events.count",
                    count: recentEvents.count,
                    zero: "Keine gespeichert",
                    one: "Eines gespeichert",
                    other: "%d gespeichert"
                ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
