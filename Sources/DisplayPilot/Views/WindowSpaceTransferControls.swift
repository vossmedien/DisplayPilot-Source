import SwiftUI

struct WindowSpaceTransferRow: View {
    let items: [WindowSpaceTransferItem]
    let isDisabled: Bool
    let onSelect: (WindowSpaceTransferItem) -> Void

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                L10n.string("windows.space.move.title", "Auf Space verschieben"),
                systemImage: "square.stack.3d.up"
            )
            .font(.caption.weight(.semibold))

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(items) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: 12, weight: .semibold))
                            Text(item.title)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if item.isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .padding(.horizontal, 8)
                    }
                    .buttonStyle(WindowSpaceTargetButtonStyle(isSelected: item.isSelected))
                    .disabled(isDisabled || item.isSelected)
                    .help(L10n.format(
                        "windows.space.move.help",
                        "Fokussiertes Fenster auf %@ verschieben.",
                        item.title
                    ))
                }
            }
        }
    }
}

struct WindowSpaceTransferMenu: View {
    let items: [WindowSpaceTransferItem]
    let isDisabled: Bool
    let onSelect: (WindowSpaceTransferItem) -> Void

    var body: some View {
        Menu {
            Section(L10n.string("windows.space.move.title", "Auf Space verschieben")) {
                ForEach(items) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        Label(
                            item.title,
                            systemImage: item.isSelected
                                ? "checkmark.circle.fill"
                                : "square.stack.3d.up"
                        )
                    }
                    .disabled(item.isSelected)
                }
            }
        } label: {
            Label(
                L10n.string("windows.space.move.short", "Space"),
                systemImage: "square.stack.3d.up"
            )
            .font(.caption.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 28)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .disabled(isDisabled || !hasAlternativeTarget)
        .help(L10n.string(
            "windows.space.move.menu.help",
            "Fokussiertes Fenster ohne Mission Control auf einen anderen Space verschieben."
        ))
    }

    private var hasAlternativeTarget: Bool {
        items.contains { !$0.isSelected }
    }
}

private struct WindowSpaceTargetButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .background(
                isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(
                        isSelected ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.09),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            }
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
