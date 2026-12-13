import SwiftUI

extension WorkspaceSetupAssistantSection {
    var readinessPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(L10n.string("workspace.setup.readiness.title", "Setup-Checkliste"), systemImage: "checklist")
                    .font(.caption.weight(.semibold))

                Text(setupReadiness.overallState.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(readinessColor(setupReadiness.overallState))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(readinessColor(setupReadiness.overallState).opacity(0.12), in: Capsule())

                Spacer()

                Button {
                    refreshReadiness()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help(L10n.string("common.refresh", "Aktualisieren"))

                Button {
                    probeHardware()
                } label: {
                    if hardwareStore.isProbingDDCControls || inputSwitchStore.isProbingDDC {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Label(L10n.string("hardware.probe", "Hardware prüfen"), systemImage: "waveform.path.ecg")
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(
                    hardwareStore.isProbingDDCControls
                        || inputSwitchStore.isProbingDDC
                        || !inputSwitchStore.isDDCProbeEnabled
                        || dimmingStore.displays.allSatisfy(\.isBuiltIn)
                )
                .help(L10n.string(
                    "hardware.probe.help",
                    "Liest DDC/CI-Capabilities und aktuelle Hardwarewerte, soweit der Monitor das erlaubt."
                ))
            }

            LazyVGrid(columns: readinessColumns, alignment: .leading, spacing: 7) {
                ForEach(setupReadiness.items) { item in
                    WorkspaceSetupReadinessRow(item: item)
                }
            }
        }
        .padding(9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    var wizardProgressPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Label(setupWizard.headline, systemImage: setupWizard.currentPhase?.systemImage ?? "wand.and.stars")
                    .font(.caption.weight(.semibold))

                Spacer()

                Text("\(Int((setupWizard.progress * 100).rounded()))%")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: setupWizard.progress)
                .controlSize(.small)

            if let currentPhase = setupWizard.currentPhase {
                HStack(alignment: .top, spacing: 8) {
                    WorkspaceSetupPhaseBadge(phase: currentPhase)

                    Text(currentPhase.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 0)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(setupWizard.phases) { phase in
                        WorkspaceSetupPhaseBadge(phase: phase)
                    }
                }
                .padding(.bottom, 1)
            }

            wizardActionRow
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(readinessColor(setupWizard.currentPhase?.state ?? .info).opacity(0.18), lineWidth: 1)
        }
    }

    var wizardActionRow: some View {
        HStack(spacing: 8) {
            Button {
                performNextWizardAction()
            } label: {
                Label(nextWizardActionTitle, systemImage: nextWizardActionImage)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .disabled(isWizardActionDisabled)

            Spacer()

            Button {
                settingsStore.setSetupAssistantCompleted(!settingsStore.settings.setupAssistant.isCompleted)
            } label: {
                Label(
                    settingsStore.settings.setupAssistant.isCompleted
                        ? L10n.string("setup.wizard.reopen", "Setup wieder öffnen")
                        : L10n.string("setup.wizard.markDone", "Als fertig markieren"),
                    systemImage: settingsStore.settings.setupAssistant.isCompleted ? "arrow.uturn.backward" : "checkmark.seal"
                )
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .disabled(!setupWizard.isOperationallyReady && !settingsStore.settings.setupAssistant.isCompleted)
            .help(L10n.string(
                "setup.wizard.markDone.help",
                "Blendet Erststart-Hinweise aus, wenn die wichtigsten Checks erledigt sind."
            ))
        }
    }

    var readinessColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 230), spacing: 8, alignment: .top)]
    }

    func readinessColor(_ state: WorkspaceSetupReadinessState) -> Color {
        switch state {
        case .ready:
            .green
        case .action:
            .orange
        case .warning:
            .yellow
        case .blocked:
            .red
        case .info:
            .secondary
        }
    }
}
