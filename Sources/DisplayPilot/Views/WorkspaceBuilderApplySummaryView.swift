import SwiftUI

struct WorkspaceBuilderApplySummaryView: View {
    let summary: WorkspaceBuilderApplySummary

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 6) {
                Text(summary.title)
                    .font(.caption.weight(.semibold))

                Text(summary.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !summary.changedGroups.isEmpty {
                    groupList
                }
            }
        }
        .padding(10)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var groupList: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                ForEach(summary.changedGroups) { group in
                    groupBadge(group)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(summary.changedGroups) { group in
                    groupBadge(group)
                }
            }
        }
    }

    private func groupBadge(_ group: WorkspaceBuilderGroup) -> some View {
        Label(group.title, systemImage: group.systemImage)
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.regularMaterial, in: Capsule())
    }

    private var systemImage: String {
        summary.canApply ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
    }

    private var tint: Color {
        summary.canApply ? .green : .orange
    }
}
