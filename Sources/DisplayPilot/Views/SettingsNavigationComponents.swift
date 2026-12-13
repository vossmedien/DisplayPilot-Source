import SwiftUI

struct SettingsSidebarRow: View {
    let section: SettingsSection
    let isSelected: Bool
    let onSelect: () -> Void
    @State var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                Image(systemName: section.systemImage)
                    .foregroundStyle(isSelected ? .white : .secondary)
                    .frame(width: 17)

                Text(section.title)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? .white : .primary)
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { isHovered = $0 }
        .displayPilotAnimation(.snappy(duration: 0.12), value: isSelected)
        .displayPilotAnimation(.snappy(duration: 0.12), value: isHovered)
        .accessibilityLabel(section.title)
        .accessibilityHint(section.subtitle)
        .accessibilityIdentifier("settings-section-\(section.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    var rowBackground: AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(.selection)
        }
        if isHovered {
            return AnyShapeStyle(.primary.opacity(0.07))
        }
        return AnyShapeStyle(.clear)
    }
}

struct SettingsSidebarGroupHeader: View {
    let group: SettingsSectionGroup
    let isExpanded: Bool
    let canCollapse: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Text(group.title)
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2.weight(.semibold))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isExpanded && !canCollapse)
        .accessibilityLabel(group.title)
        .accessibilityValue(isExpanded
            ? L10n.string("settings.group.expanded", "Aufgeklappt")
            : L10n.string("settings.group.collapsed", "Eingeklappt"))
        .accessibilityHint(isExpanded && !canCollapse
            ? L10n.string(
                "settings.group.active.hint",
                "Wähle zuerst einen Bereich in einer anderen Gruppe, um diese Gruppe einzuklappen."
            )
            : L10n.string(
                "settings.group.toggle.hint",
                "Blendet die zugehörigen Einstellungen ein oder aus."
            ))
        .accessibilityIdentifier("settings-group-\(group.rawValue)")
    }
}

struct SettingsDetailHeader: View {
    @Environment(\.featureCenterTextSize) private var textSize
    let section: SettingsSection

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: section.systemImage)
                .featureCenterFont(size: 22, weight: .semibold)
                .foregroundStyle(.secondary)
                .frame(width: 28 * textSize.scale)

            VStack(alignment: .leading, spacing: 4) {
                Text(section.title)
                    .featureCenterFont(.title3, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)

                Text(section.subtitle)
                    .featureCenterFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(section.title). \(section.subtitle)")
        .accessibilityIdentifier("settings-header-\(section.rawValue)")
    }
}
