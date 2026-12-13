import SwiftUI

struct WorkspaceSetupPhaseBadge: View {
    let phase: WorkspaceSetupWizardPhase

    var body: some View {
        Label(phase.title, systemImage: phase.systemImage)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(stateColor)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(stateColor.opacity(0.11), in: Capsule())
            .help(phase.detail)
    }

    private var stateColor: Color {
        WorkspaceSetupStateColor.color(for: phase.state)
    }
}

struct WorkspaceSetupReadinessRow: View {
    let item: WorkspaceSetupReadinessItem

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(stateColor)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)

                    Text(item.state.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(stateColor)
                        .lineLimit(1)
                }

                Text(item.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
            }

            Spacer(minLength: 0)
        }
        .padding(7)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(stateColor.opacity(0.18), lineWidth: 1)
        }
        .help(item.detail)
    }

    private var stateColor: Color {
        WorkspaceSetupStateColor.color(for: item.state)
    }
}

struct WorkspaceSetupDisplayChip: View {
    let title: String
    let systemImage: String
    let subtitle: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } icon: {
            Image(systemName: systemImage)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(.thinMaterial, in: Capsule())
        .overlay {
            Capsule()
                .stroke(.primary.opacity(0.10), lineWidth: 1)
        }
    }
}

enum WorkspaceSetupStateColor {
    static func color(for state: WorkspaceSetupReadinessState) -> Color {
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
