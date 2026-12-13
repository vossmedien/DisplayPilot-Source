import SwiftUI

struct HardwareHDRControl: View {
    let title: String
    let mode: DisplayHDRMode
    let capability: DisplayHardwareCapability

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: statusSymbolName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(statusColor)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.caption.weight(.semibold))

                    Text(L10n.string("hardware.hdr.systemStatus", "Systemstatus"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.thinMaterial, in: Capsule())
                }

                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button {
                SystemSettingsService.openDisplaySettings()
            } label: {
                Label(L10n.string("hardware.hdr.openSettings", "Display-Einstellungen"), systemImage: "gearshape")
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help(L10n.string("hardware.hdr.openSettings.help", "Öffnet die macOS Display-Einstellungen für den System-HDR-Schalter."))
        }
        .padding(9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.primary.opacity(0.08), lineWidth: 1)
        }
        .help(capability.detail)
    }

    private var detail: String {
        switch mode {
        case .active, .availableInactive:
            L10n.string(
                "hardware.hdr.toggle.unavailable",
                "DisplayPilot kann den macOS-HDR-Schalter aktuell nur anzeigen. Umschalten erfolgt über die Display-Einstellungen."
            )
        case .sdr, .unknown:
            capability.detail
        }
    }

    private var statusSymbolName: String {
        switch mode {
        case .active:
            "checkmark.circle.fill"
        case .availableInactive:
            "circle.lefthalf.filled"
        case .sdr:
            "circle"
        case .unknown:
            "questionmark.circle"
        }
    }

    private var statusColor: Color {
        switch mode {
        case .active:
            .green
        case .availableInactive:
            .orange
        case .sdr, .unknown:
            .secondary
        }
    }
}
