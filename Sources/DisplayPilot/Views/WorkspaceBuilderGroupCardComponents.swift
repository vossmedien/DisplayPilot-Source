import SwiftUI

struct WorkspaceBuilderGroupStateBadge: View {
    let title: String
    let systemImage: String
    let tint: Color

    var body: some View {
        Label(title, systemImage: systemImage)
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

struct WorkspaceBuilderGroupNoticeView: View {
    let notice: WorkspaceBuilderGroupNotice

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: notice.tone.systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(notice.tone.tint)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title)
                    .font(.caption.weight(.semibold))
                Text(notice.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(notice.tone.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct WorkspaceBuilderGroupSelectionSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "list.bullet.rectangle")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            content
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private extension WorkspaceBuilderGroupNotice.Tone {
    var systemImage: String {
        switch self {
        case .info:
            "info.circle.fill"
        case .warning:
            "exclamationmark.triangle.fill"
        case .experimental:
            "testtube.2"
        }
    }

    var tint: Color {
        switch self {
        case .info:
            .secondary
        case .warning:
            .orange
        case .experimental:
            .purple
        }
    }
}
