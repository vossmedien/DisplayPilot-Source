import SwiftUI

struct WindowRecentLayoutStrip: View {
    let snapshots: [WindowLayoutSnapshot]
    let selectedSnapshotID: String?
    let isDisabled: Bool
    let onApply: (WindowLayoutSnapshot) -> Void
    let onOpenSettings: () -> Void

    private let columns = Array(
        repeating: GridItem(.flexible(minimum: 96), spacing: 6),
        count: 3
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label(
                    L10n.string("windows.layout.recent", "Letzte Layouts"),
                    systemImage: "clock.arrow.circlepath"
                )
                .font(.caption.weight(.semibold))

                Spacer()

                Button {
                    onOpenSettings()
                } label: {
                    Label(L10n.string("common.more", "Mehr"), systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon)
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            if snapshots.isEmpty {
                Button {
                    onOpenSettings()
                } label: {
                    Label(
                        L10n.string("windows.layout.create", "Fensterlayout erstellen"),
                        systemImage: "plus"
                    )
                    .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.glass)
            } else {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(snapshots.prefix(3)) { snapshot in
                        Button {
                            onApply(snapshot)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(snapshot.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text(L10n.format(
                                    "windows.layout.windowCount",
                                    "%d Fenster",
                                    snapshot.windows.count
                                ))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                            .padding(.horizontal, 8)
                        }
                        .buttonStyle(WindowRecentLayoutButtonStyle(
                            isSelected: selectedSnapshotID == snapshot.id
                        ))
                        .disabled(isDisabled)
                        .help(L10n.format(
                            "windows.layout.apply.named.help",
                            "Fensterlayout %@ anwenden.",
                            snapshot.name
                        ))
                    }
                }
            }
        }
    }
}

private struct WindowRecentLayoutButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .background(
                isSelected ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(
                        isSelected ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.09),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            }
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
