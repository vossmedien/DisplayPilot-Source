import SwiftUI

extension SettingsView {
    var ddcBridgeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "DDC/CI Bridge", systemImage: "cable.connector")

                Spacer()

                Button {
                    inputSwitchStore.probeDDCBridge(displays: dimmingStore.displays)
                } label: {
                    if inputSwitchStore.isProbingDDC {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(L10n.string("common.check", "Prüfen"), systemImage: "waveform.path.ecg")
                    }
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.isProbingDDC || !inputSwitchStore.isDDCProbeEnabled)
            }

            if inputSwitchStore.ddcDiagnostics.isEmpty {
                Text(L10n.string("settings.noDiagnostics", "Noch keine Diagnose ausgeführt."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(inputSwitchStore.ddcDiagnostics) { diagnostic in
                        DDCBridgeDiagnosticRow(
                            diagnostic: diagnostic,
                            displayName: displayNameStore.displayName(for: diagnostic.display)
                        )
                    }
                }
            }

            if let message = inputSwitchStore.ddcLastMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let error = inputSwitchStore.ddcLastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct DDCBridgeDiagnosticRow: View {
    let diagnostic: DDCBridgeDiagnostic
    let displayName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: diagnostic.isAvailable ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(diagnostic.isAvailable ? .green : .orange)
                    .font(.system(size: 15, weight: .semibold))

                VStack(alignment: .leading, spacing: 1) {
                    Text(displayName)
                        .font(.subheadline.weight(.semibold))

                    Text(diagnostic.hardwareID)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(diagnostic.stateTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(diagnostic.isAvailable ? .green : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())
            }

            Text(diagnostic.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(.primary.opacity(0.10), lineWidth: 1)
        }
    }
}
