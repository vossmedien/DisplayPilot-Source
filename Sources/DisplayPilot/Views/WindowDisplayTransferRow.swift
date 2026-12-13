import SwiftUI

struct WindowDisplayTransferItem: Identifiable, Equatable {
    let displayKey: String
    let title: String
    let isBuiltIn: Bool
    let isSelected: Bool

    var id: String { displayKey }
}

struct WindowDisplayTransferRow: View {
    let items: [WindowDisplayTransferItem]
    let isDisabled: Bool
    let onSelect: (WindowDisplayTransferItem) -> Void

    private let columns = [GridItem(.adaptive(minimum: 112), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                L10n.string("windows.display.move.title", "Auf Display verschieben"),
                systemImage: "display.2"
            )
            .font(.caption.weight(.semibold))

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(items) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: item.isBuiltIn ? "laptopcomputer" : "display")
                                .font(.system(size: 13, weight: .semibold))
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
                    .buttonStyle(WindowDisplayTargetButtonStyle(isSelected: item.isSelected))
                    .disabled(isDisabled || item.isSelected)
                    .help(L10n.format(
                        "windows.display.move.help",
                        "Fokussiertes Fenster auf %@ verschieben.",
                        item.title
                    ))
                }
            }
        }
    }
}

struct WindowDisplayTransferMenu: View {
    let items: [WindowDisplayTransferItem]
    let isDisabled: Bool
    let onSelect: (WindowDisplayTransferItem) -> Void

    var body: some View {
        Menu {
            Section(L10n.string("windows.display.move.title", "Auf Display verschieben")) {
                ForEach(items) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        Label(
                            item.title,
                            systemImage: item.isSelected
                                ? "checkmark.circle.fill"
                                : (item.isBuiltIn ? "laptopcomputer" : "display")
                        )
                    }
                    .disabled(item.isSelected)
                }
            }

            if !hasAlternativeTarget {
                Divider()
                Button {} label: {
                    Label(
                        L10n.string(
                            "windows.display.move.unavailable",
                            "Keine weiteren erweiterten Displays"
                        ),
                        systemImage: "rectangle.on.rectangle.slash"
                    )
                }
                .disabled(true)
            }
        } label: {
            Label(
                L10n.string("windows.display.move.short", "Display"),
                systemImage: "display.2"
            )
            .font(.caption.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 28)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .disabled(isDisabled)
        .help(L10n.string(
            "windows.display.move.menu.help",
            "Fokussiertes Fenster auf ein anderes erweitertes Display verschieben."
        ))
    }

    private var hasAlternativeTarget: Bool {
        items.contains { !$0.isSelected }
    }
}

private struct WindowDisplayTargetButtonStyle: ButtonStyle {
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
