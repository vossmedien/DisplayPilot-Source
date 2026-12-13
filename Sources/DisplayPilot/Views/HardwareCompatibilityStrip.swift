import SwiftUI

enum HardwareCompatibilityStripStyle {
    case detailed
    case compact
}

struct HardwareCompatibilityStrip: View {
    let summary: DiagnosticsCompatibilitySummary
    let isProbing: Bool
    let style: HardwareCompatibilityStripStyle
    let onProbe: () -> Void

    init(
        summary: DiagnosticsCompatibilitySummary,
        isProbing: Bool,
        style: HardwareCompatibilityStripStyle = .detailed,
        onProbe: @escaping () -> Void
    ) {
        self.summary = summary
        self.isProbing = isProbing
        self.style = style
        self.onProbe = onProbe
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbolName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(symbolColor)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(L10n.string("hardware.compatibility.title", "Kompatibilitätscheck"))
                        .font(.caption.weight(.semibold))

                    Text(stateTitle(summary.overallState))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(symbolColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(symbolColor.opacity(0.12), in: Capsule())
                }

                if style == .detailed {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(compactDetail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }

            Spacer(minLength: 8)

            if style == .detailed {
                Text(countSummary)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            if summary.externalDisplayCount > 0 {
                Button {
                    onProbe()
                } label: {
                    if isProbing {
                        ProgressView()
                            .controlSize(style == .compact ? .mini : .small)
                    } else if style == .compact {
                        Image(systemName: "waveform.path.ecg")
                    } else {
                        Text(L10n.string("hardware.compatibility.probe", "Prüfen"))
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(isProbing)
                .help(L10n.string("hardware.probe.help", "Liest DDC/CI-Capabilities und aktuelle Hardwarewerte, soweit der Monitor das erlaubt."))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, style == .compact ? 6 : 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var countSummary: String {
        L10n.format(
            "hardware.compatibility.counts",
            "%d extern · %d bereit · %d teilweise · %d nicht unterstützt",
            summary.externalDisplayCount,
            summary.readyDisplayCount,
            summary.partialDisplayCount,
            summary.unsupportedDisplayCount
        )
    }

    private var compactDetail: String {
        summary.externalDisplayCount == 0 ? detail : countSummary
    }

    private var detail: String {
        switch summary.overallState {
        case "ready":
            L10n.string("hardware.compatibility.readyDetail", "Hardwarefunktionen wurden für die angeschlossenen externen Displays verifiziert.")
        case "partial":
            L10n.string("hardware.compatibility.partialDetail", "Layout, Skalierung und Software-Abdunklung sind nutzbar; echte Helligkeit, Input und Power hängen von DDC/CI oder webOS ab.")
        case "builtInOnly":
            L10n.string("hardware.compatibility.builtInOnlyDetail", "Nur das interne Display ist verbunden. Externe Monitorfunktionen erscheinen, sobald Displays angeschlossen sind.")
        default:
            L10n.string("hardware.compatibility.unsupportedDetail", "Für die externen Displays ist noch kein stabiles Hardware-Backend bestätigt. Layout und Software-Abdunklung bleiben verfügbar.")
        }
    }

    private var symbolName: String {
        switch summary.overallState {
        case "ready":
            "checkmark.circle.fill"
        case "partial", "builtInOnly":
            "exclamationmark.circle"
        default:
            "xmark.circle"
        }
    }

    private var symbolColor: Color {
        switch summary.overallState {
        case "ready":
            .green
        case "partial", "builtInOnly":
            .orange
        default:
            .red
        }
    }

    private func stateTitle(_ state: String) -> String {
        switch state {
        case "ready":
            L10n.string("diagnostics.compatibility.ready", "bereit")
        case "partial":
            L10n.string("diagnostics.compatibility.partial", "teilweise")
        case "unsupported":
            L10n.string("diagnostics.compatibility.unsupported", "nicht unterstützt")
        case "builtInOnly":
            L10n.string("diagnostics.compatibility.builtInOnly", "nur internes Display")
        default:
            state
        }
    }
}
