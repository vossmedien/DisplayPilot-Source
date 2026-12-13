import SwiftUI

struct DiagnosticsCompatibilitySummaryView: View {
    let summary: DiagnosticsCompatibilitySummary
    let onCopyStatus: () -> Void

    init(
        summary: DiagnosticsCompatibilitySummary,
        onCopyStatus: @escaping () -> Void = {}
    ) {
        self.summary = summary
        self.onCopyStatus = onCopyStatus
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbolName)
                    .foregroundStyle(symbolColor)

                Text(L10n.string("diagnostics.compatibility.title", "Kompatibilität"))
                    .font(.caption.weight(.semibold))

                Text(stateTitle(summary.overallState))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(symbolColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())

                Spacer()

                Button(action: onCopyStatus) {
                    Label(L10n.string("diagnostics.compatibility.copy", "Status kopieren"), systemImage: "doc.on.doc")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help(L10n.string("diagnostics.compatibility.copy.help", "Kopiert den Kompatibilitätsstatus als redigiertes JSON."))

                Text(countSummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            VStack(alignment: .leading, spacing: 5) {
                ForEach(summary.displays) { display in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(display.label)
                            .font(.caption.monospaced().weight(.semibold))
                            .frame(width: 78, alignment: .leading)

                        Text(stateTitle(display.state))
                            .font(.caption)
                            .foregroundStyle(color(for: display.state))
                            .frame(width: 92, alignment: .leading)

                        Text(displayDetail(display))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Text(stateNote)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !summary.qaChecks.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.string("diagnostics.compatibility.qa.title", "QA-Schritte"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(summary.qaChecks.prefix(3)) { check in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: qaSymbol(for: check.level))
                                .font(.caption2)
                                .foregroundStyle(qaColor(for: check.level))
                                .frame(width: 12)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(localizedQATitle(check))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.primary)

                                Text(localizedQADetail(check))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var countSummary: String {
        L10n.format(
            "diagnostics.compatibility.counts",
            "%d extern · %d bereit · %d teilweise · %d nicht unterstützt",
            summary.externalDisplayCount,
            summary.readyDisplayCount,
            summary.partialDisplayCount,
            summary.unsupportedDisplayCount
        )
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
        color(for: summary.overallState)
    }

    private var stateNote: String {
        switch summary.overallState {
        case "ready":
            L10n.string("diagnostics.compatibility.readyNote", "Die angeschlossenen externen Displays haben ein verifiziertes Hardware-Backend.")
        case "partial":
            L10n.string("diagnostics.compatibility.partialNote", "Grundfunktionen sind verfügbar; einzelne Hardwarefunktionen hängen vom Monitor und DDC/CI ab.")
        case "builtInOnly":
            L10n.string("diagnostics.compatibility.builtInOnlyNote", "Aktuell ist nur das interne Display angeschlossen.")
        default:
            L10n.string("diagnostics.compatibility.unsupportedNote", "Für die angeschlossenen Displays konnte kein nutzbares Hardware-Backend bestätigt werden.")
        }
    }

    private func displayDetail(_ display: DiagnosticsDisplayCompatibility) -> String {
        let input = display.inputBackend.map(backendTitle) ?? capabilityStateTitle(display.inputSwitchingState)
        let volume = display.volumeState == DisplayCapabilityState.supported.rawValue
            ? backendTitle(display.volumeBackend)
            : capabilityStateTitle(display.volumeState)

        return L10n.format(
            "diagnostics.compatibility.displayDetail",
            "DDC %@ · Input %@ · Helligkeit %@ · Lautstärke %@",
            capabilityStateTitle(display.ddcState),
            input,
            backendTitle(display.brightnessBackend),
            volume
        )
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

    private func capabilityStateTitle(_ state: String) -> String {
        if let state = DisplayCapabilityState(rawValue: state) {
            return state.title
        }

        return state
    }

    private func backendTitle(_ backend: String) -> String {
        if let backend = DisplayCapabilityBackend(rawValue: backend) {
            return backend.title
        }

        return backend
    }

    private func color(for state: String) -> Color {
        switch state {
        case "ready":
            .green
        case "partial", "builtInOnly":
            .orange
        default:
            .red
        }
    }

    private func localizedQATitle(_ check: DiagnosticsQACheck) -> String {
        L10n.string("diagnostics.compatibility.qa.\(check.id).title", check.title)
    }

    private func localizedQADetail(_ check: DiagnosticsQACheck) -> String {
        L10n.string("diagnostics.compatibility.qa.\(check.id).detail", check.detail)
    }

    private func qaSymbol(for level: String) -> String {
        switch level {
        case "action":
            "play.circle"
        case "warning":
            "exclamationmark.triangle"
        default:
            "info.circle"
        }
    }

    private func qaColor(for level: String) -> Color {
        switch level {
        case "action":
            .blue
        case "warning":
            .orange
        default:
            .secondary
        }
    }
}
