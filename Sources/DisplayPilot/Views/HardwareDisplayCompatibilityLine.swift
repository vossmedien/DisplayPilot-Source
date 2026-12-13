import SwiftUI

struct HardwareDisplayCompatibilityLine: View {
    let compatibility: DiagnosticsDisplayCompatibility?

    var body: some View {
        HStack(spacing: 6) {
            Label(stateTitle, systemImage: symbolName)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(symbolColor)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(symbolColor.opacity(0.12), in: Capsule())

            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Spacer(minLength: 0)
        }
        .help(helpText)
    }

    private var stateTitle: String {
        switch compatibility?.state {
        case "ready":
            L10n.string("diagnostics.compatibility.ready", "bereit")
        case "partial":
            L10n.string("diagnostics.compatibility.partial", "teilweise")
        case "unsupported":
            L10n.string("diagnostics.compatibility.unsupported", "nicht unterstützt")
        case "builtInOnly":
            L10n.string("diagnostics.compatibility.builtInOnly", "nur internes Display")
        default:
            L10n.string("hardware.capability.unknown", "Unbekannt")
        }
    }

    private var detail: String {
        guard let compatibility else {
            return L10n.string(
                "hardware.displayCompatibility.unknownDetail",
                "Kompatibilität wird nach dem nächsten Display-Refresh bewertet."
            )
        }

        if compatibility.isBuiltIn {
            return L10n.string(
                "hardware.displayCompatibility.builtInDetail",
                "Internes Display nutzt native macOS-Steuerung."
            )
        }

        switch compatibility.state {
        case "ready":
            return L10n.string(
                "hardware.displayCompatibility.readyDetail",
                "Hardware-Backend für dieses Display bestätigt."
            )
        case "partial":
            if compatibility.ddcState == "unknown" {
                return L10n.string(
                    "hardware.displayCompatibility.partialUnprobedDetail",
                    "Grundfunktionen verfügbar; DDC/CI noch nicht geprüft."
                )
            }

            return L10n.string(
                "hardware.displayCompatibility.partialDetail",
                "Grundfunktionen verfügbar; einzelne Hardwarefunktionen hängen vom Monitor ab."
            )
        default:
            return L10n.string(
                "hardware.displayCompatibility.unsupportedDetail",
                "Kein Hardware-Backend bestätigt; Layout und Software-Abdunklung bleiben nutzbar."
            )
        }
    }

    private var helpText: String {
        "\(stateTitle): \(detail)"
    }

    private var symbolName: String {
        switch compatibility?.state {
        case "ready":
            "checkmark.circle.fill"
        case "partial", "builtInOnly":
            "exclamationmark.circle"
        case "unsupported":
            "xmark.circle"
        default:
            "questionmark.circle"
        }
    }

    private var symbolColor: Color {
        switch compatibility?.state {
        case "ready":
            .green
        case "partial", "builtInOnly":
            .orange
        case "unsupported":
            .red
        default:
            .secondary
        }
    }
}
