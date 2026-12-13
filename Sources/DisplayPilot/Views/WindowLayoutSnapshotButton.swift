import SwiftUI

struct WindowLayoutSnapshotButton: View {
    let snapshot: WindowLayoutSnapshot
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.on.rectangle")
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    Text(snapshot.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(snapshotButtonSummary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(rowBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(snapshot.name)
    }

    private var snapshotButtonSummary: String {
        let windows = L10n.plural(
            "windows.layout.windowCount",
            count: snapshot.windows.count,
            zero: "Keine Fenster",
            one: "Ein Fenster",
            other: "%d Fenster"
        )
        guard snapshot.includesWindowTabGroups else { return windows }
        let stacks = L10n.plural(
            "windows.layout.stackCount",
            count: snapshot.windowTabGroups.count,
            zero: "Keine Stapel",
            one: "Ein Stapel",
            other: "%d Stapel"
        )
        return "\(windows) · \(stacks)"
    }

    private var rowBackground: AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(.selection.opacity(0.22))
        }
        if isHovering {
            return AnyShapeStyle(.primary.opacity(0.08))
        }
        return AnyShapeStyle(.clear)
    }
}
