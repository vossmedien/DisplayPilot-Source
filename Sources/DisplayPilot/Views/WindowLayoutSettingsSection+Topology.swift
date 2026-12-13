import SwiftUI

extension WindowLayoutSettingsSection {
    var topologyBindingCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "link.badge.plus")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.string("windows.layout.topology.title", "Automatisch für aktuelle Monitore"))
                    .font(.caption.weight(.semibold))

                Text(topologyBindingDetail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            Button {
                windowLayoutStore.bindSelectedLayout(to: displayStore.snapshot)
            } label: {
                Label(
                    L10n.string("windows.layout.topology.bind", "Ausgewähltes Layout verwenden"),
                    systemImage: "link"
                )
            }
            .buttonStyle(.glass)
            .disabled(
                windowLayoutStore.selectedSnapshot == nil ||
                    windowLayoutStore.topologyKey(for: displayStore.snapshot) == nil
            )
            .help(L10n.string(
                "windows.layout.topology.bind.help",
                "Verknüpft das ausgewählte Fensterlayout mit der aktuellen erweiterten Monitor-Konstellation."
            ))
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var topologyBindingDetail: String {
        guard windowLayoutStore.topologyKey(for: displayStore.snapshot) != nil else {
            return L10n.string(
                "windows.layout.topology.unavailable",
                "Verfügbar, sobald mehrere Displays erweitert aktiv sind."
            )
        }

        if let snapshot = windowLayoutStore.boundSnapshot(for: displayStore.snapshot) {
            guard snapshot.autoRestoreEnabled else {
                return L10n.format(
                    "windows.layout.topology.disabled",
                    "„%@“ ist mit dieser Monitor-Konstellation verknüpft, aber die automatische Wiederherstellung ist ausgeschaltet.",
                    snapshot.name
                )
            }
            return L10n.format(
                "windows.layout.topology.bound",
                "Beim Wiederanschließen dieser Monitor-Konstellation wird „%@“ automatisch wiederhergestellt.",
                snapshot.name
            )
        }

        return L10n.string(
            "windows.layout.topology.unbound",
            "Noch kein Fensterlayout für diese Monitor-Konstellation verknüpft."
        )
    }
}
