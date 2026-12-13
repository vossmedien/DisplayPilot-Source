import SwiftUI

struct WorkspaceAutopilotPreviewCard: View {
    @ObservedObject var store: WorkspaceAutopilotStore
    @State private var confirmsRiskyActions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let plan = store.previewPlan {
                Text(L10n.format("workspace.autopilot.previewTitle", "Vorschau: %@", plan.profileName))
                    .font(.headline)
                Text(L10n.string(
                    "workspace.autopilot.previewHint",
                    "DisplayPilot prüft zuerst alle Voraussetzungen, wendet den Plan an und bestätigt danach jeden Zielzustand."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                WorkspaceScenePhaseStrip(activePhase: store.pipelinePhase)
                stepList(plan)
                if let completion = store.completion {
                    WorkspaceSceneResultBanner(
                        completion: completion,
                        message: store.lastError ?? store.lastMessage
                    )
                }
                controls(plan)
            } else if store.canUndo {
                if store.completion == .restoreDegraded, let plan = store.restorePlan {
                    WorkspaceSceneResultBanner(
                        completion: .restoreDegraded,
                        message: store.lastError
                    )
                    stepList(plan)
                }
                if store.isRunning {
                    Text(store.pipelinePhase?.title ?? L10n.string("workspace.scene.phase.rollback", "Wiederherstellen"))
                        .font(.caption).foregroundStyle(.secondary)
                    ProgressView(value: store.progress)
                        .accessibilityLabel(L10n.string("workspace.autopilot.progress", "Workspace-Fortschritt"))
                } else {
                    rollbackButton
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.blue.opacity(0.35), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.string("workspace.autopilot.accessibility", "Workspace-Szene, Plan und Fortschritt"))
        .onChange(of: store.previewPlan?.id) { _, _ in
            confirmsRiskyActions = false
        }
    }

    private var header: some View {
        HStack {
            Label(L10n.string("workspace.autopilot.title", "Workspace Scenes"), systemImage: "checklist.checked")
                .font(.headline.weight(.semibold))
            Spacer()
            if store.isRunning { ProgressView().controlSize(.small) }
        }
    }

    private func stepList(_ plan: WorkspaceAutopilotPlan) -> some View {
        VStack(spacing: 0) {
            ForEach(plan.steps) { step in
                WorkspaceAutopilotStepRow(
                    step: step,
                    result: store.stepResults.first { $0.stepID == step.id },
                    canRetry: store.canRetry(stepID: step.id),
                    retry: { confirmation in
                        store.retry(
                            stepID: step.id,
                            confirmsRiskyAction: confirmation
                        )
                    }
                )
                if step.id != plan.steps.last?.id { Divider().padding(.leading, 34) }
            }
        }
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    @ViewBuilder
    private func controls(_ plan: WorkspaceAutopilotPlan) -> some View {
        if store.isRunning {
            ProgressView(value: store.progress)
                .accessibilityLabel(L10n.string("workspace.autopilot.progress", "Workspace-Fortschritt"))
            Button(role: .cancel) { store.cancel() } label: {
                Label(L10n.string("workspace.autopilot.cancel", "Abbrechen und sicher wiederherstellen"), systemImage: "stop.circle")
            }
        } else if store.completion == nil {
            confirmationAndApply(plan)
        } else {
            HStack {
                Button(L10n.string("general.close", "Schließen")) {
                    confirmsRiskyActions = false
                    store.dismissPreview()
                }
                Spacer()
                if store.canUndo { rollbackButton }
            }
        }
    }

    private func confirmationAndApply(_ plan: WorkspaceAutopilotPlan) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if plan.requiresConfirmation {
                Toggle(isOn: $confirmsRiskyActions) {
                    Text(L10n.string("workspace.autopilot.riskyConfirmation", "Ich bestätige die separat markierten, sicher vorgeprüften App-Beendigungen."))
                }
                .toggleStyle(.checkbox)
            }
            HStack {
                Button {
                    let confirmation = confirmsRiskyActions
                    confirmsRiskyActions = false
                    store.startPrepared(confirmsRiskyActions: confirmation)
                } label: {
                    Label(L10n.string("workspace.autopilot.apply", "Geprüfte Szene anwenden"), systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!plan.canApply || (plan.requiresConfirmation && !confirmsRiskyActions))
                Button(L10n.string("general.cancel", "Abbrechen")) {
                    confirmsRiskyActions = false
                    store.dismissPreview()
                }
            }
        }
    }

    private var rollbackButton: some View {
        Button { store.undo() } label: {
            Label(L10n.string("workspace.autopilot.undo", "Vorherigen Zustand wiederherstellen"), systemImage: "arrow.uturn.backward")
        }
        .buttonStyle(.glass)
        .disabled(store.isRunning)
    }
}
