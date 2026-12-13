import SwiftUI

struct WorkspaceBuilderGroupCard<Content: View>: View {
    let group: WorkspaceBuilderGroup
    @Binding var isEnabled: Bool
    let savedValue: String
    let savedDetail: String?
    let notice: WorkspaceBuilderGroupNotice?
    let captureAction: () -> Void
    @ViewBuilder var content: Content

    init(
        group: WorkspaceBuilderGroup,
        isEnabled: Binding<Bool>,
        savedValue: String,
        savedDetail: String? = nil,
        notice: WorkspaceBuilderGroupNotice? = nil,
        captureAction: @escaping () -> Void,
        @ViewBuilder content: () -> Content = { EmptyView() }
    ) {
        self.group = group
        self._isEnabled = isEnabled
        self.savedValue = savedValue
        self.savedDetail = savedDetail
        self.notice = notice
        self.captureAction = captureAction
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            savedValueRow
            applyToggleRow
            noticeView
            controls
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(cardBorder)
        .help(helpText)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: group.systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(iconStyle)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(group.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    groupNumberBadge
                }

                Text(group.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            WorkspaceBuilderGroupStateBadge(
                title: applyStateTitle,
                systemImage: isEnabled ? "checkmark.circle.fill" : "minus.circle",
                tint: isEnabled ? .accentColor : .secondary
            )
        }
    }

    private var groupNumberBadge: some View {
        Text(L10n.format("workspace.builder.group.number", "Bereich %d", group.stepNumber))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary.opacity(0.7), in: Capsule())
    }

    private var savedValueRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(L10n.string("workspace.builder.group.saved", "Gespeichert"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(savedValue)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isEnabled ? .primary : .secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)

                if let savedDetail {
                    Text(savedDetail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var applyToggleRow: some View {
        Toggle(isOn: $isEnabled) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("workspace.builder.group.applyToggle", "Beim Anwenden ändern"))
                    .font(.caption.weight(.semibold))
                Text(applyStateDescription)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .toggleStyle(.switch)
    }

    @ViewBuilder
    private var noticeView: some View {
        if let notice {
            WorkspaceBuilderGroupNoticeView(notice: notice)
        }
    }

    @ViewBuilder
    private var controls: some View {
        if isEnabled {
            selectionSection
            captureButton
        } else {
            Text(L10n.string(
                "workspace.builder.group.disabled",
                "Dieser Bereich bleibt beim Anwenden unverändert."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var selectionSection: some View {
        if let selectionTitle = group.actionLabels.selectionTitle {
            WorkspaceBuilderGroupSelectionSection(title: selectionTitle) {
                content
            }
        } else {
            content
        }
    }

    private var captureButton: some View {
        Button {
            captureAction()
        } label: {
            Label(
                group.actionLabels.captureTitle,
                systemImage: "arrow.down.doc"
            )
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .help(group.actionLabels.captureHelp)
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(isEnabled ? Color.accentColor.opacity(0.32) : Color.primary.opacity(0.08), lineWidth: 1)
    }

    private var iconStyle: AnyShapeStyle {
        isEnabled ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary)
    }

    private var applyStateTitle: String {
        isEnabled
            ? L10n.string("workspace.builder.group.enabled", "Wird geändert")
            : L10n.string("workspace.builder.group.disabled.short", "Nicht ändern")
    }

    private var applyStateDescription: String {
        isEnabled
            ? L10n.string("workspace.builder.group.enabled.detail", "DisplayPilot wendet den gespeicherten Wert an.")
            : L10n.string("workspace.builder.group.disabled.detail", "Gespeicherte Werte bleiben erhalten, werden aber nicht angewendet.")
    }

    private var helpText: String {
        L10n.format(
            "workspace.builder.group.help",
            "%@: %@",
            group.title,
            applyStateDescription
        )
    }
}
