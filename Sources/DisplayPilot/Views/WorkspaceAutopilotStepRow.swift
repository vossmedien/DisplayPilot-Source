import SwiftUI

struct WorkspaceAutopilotStepRow: View {
    let step: WorkspaceAutopilotStep
    let result: WorkspaceAutopilotStepResult?
    let canRetry: Bool
    let retry: (Bool) -> Void

    @State private var confirmsRiskyRetry = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Image(systemName: step.systemImage).frame(width: 24).foregroundStyle(iconColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(step.title).font(.subheadline.weight(.medium))
                    Text(result?.explanation ?? step.explanation)
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if step.requiresConfirmation {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .accessibilityLabel(L10n.string("workspace.autopilot.risky", "Bestätigung erforderlich"))
                }
                status
            }
            if canRetry {
                if step.requiresConfirmation {
                    Toggle(isOn: $confirmsRiskyRetry) {
                        Text(L10n.string(
                            "workspace.scene.retryRiskyConfirmation",
                            "Ich bestätige diese sicher vorgeprüfte App-Beendigung für den nächsten Versuch."
                        ))
                    }
                    .toggleStyle(.checkbox)
                    .padding(.leading, 33)
                }
                Button {
                    let confirmation = confirmsRiskyRetry
                    confirmsRiskyRetry = false
                    retry(confirmation)
                } label: {
                    Label(L10n.string("workspace.scene.retryStep", "Nur diesen Schritt erneut versuchen"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.link)
                .padding(.leading, 33)
                .disabled(step.requiresConfirmation && !confirmsRiskyRetry)
            }
            if let diagnostics = result?.diagnosticDetails, !diagnostics.isEmpty {
                DisclosureGroup(L10n.string("workspace.scene.diagnostics", "Technische Diagnose")) {
                    Text(diagnostics.joined(separator: "\n"))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption)
                .padding(.leading, 33)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }

    private var status: some View {
        let outcome = result?.outcome ?? .pending
        return Label(outcome.title, systemImage: outcome.systemImage)
            .labelStyle(.iconOnly)
            .foregroundStyle(color(for: outcome))
            .accessibilityLabel(outcome.title)
    }

    private func color(for outcome: WorkspaceAutopilotStepOutcome) -> Color {
        switch outcome {
        case .success: .green
        case .failed: .red
        case .running: .blue
        case .degraded: .orange
        case .pending, .skipped: .secondary
        }
    }

    private var iconColor: Color { step.risk == .dangerous ? .orange : .primary }
}

struct WorkspaceScenePhaseStrip: View {
    let activePhase: WorkspaceScenePipelinePhase?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            phaseTimeline
            Label(
                activePhase.map { L10n.format("workspace.scene.currentPhase", "Aktuelle Phase: %@", $0.title) }
                    ?? L10n.string("workspace.scene.phase.plan", "Plan"),
                systemImage: "arrow.right.circle"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(activePhase.map { L10n.format("workspace.scene.currentPhase", "Aktuelle Phase: %@", $0.title) } ?? "")
    }

    private var phaseTimeline: some View {
        HStack(spacing: 6) {
            ForEach(WorkspaceScenePipelinePhase.allCases, id: \.self) { phase in
                Text(phase.title)
                    .font(.caption2.weight(phase == activePhase ? .semibold : .regular))
                    .foregroundStyle(phase == activePhase ? .primary : .secondary)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(phase == activePhase ? Color.accentColor.opacity(0.15) : Color.clear, in: Capsule())
            }
        }
    }
}

struct WorkspaceSceneResultBanner: View {
    let completion: WorkspaceSceneCompletion
    let message: String?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: image)
            VStack(alignment: .leading, spacing: 2) {
                Text(completion.title).font(.subheadline.weight(.semibold))
                if let message { Text(message).font(.caption) }
            }
        }
            .foregroundStyle(color)
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    private var image: String {
        switch completion {
        case .success: "checkmark.seal.fill"
        case .degraded, .restoreDegraded: "exclamationmark.triangle.fill"
        case .failed: "xmark.octagon.fill"
        case .cancelled, .rolledBack: "arrow.uturn.backward.circle.fill"
        }
    }

    private var color: Color {
        switch completion {
        case .success: .green
        case .degraded, .restoreDegraded: .orange
        case .failed: .red
        case .cancelled, .rolledBack: .secondary
        }
    }
}
