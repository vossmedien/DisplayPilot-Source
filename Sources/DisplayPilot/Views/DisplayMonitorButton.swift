import SwiftUI

enum DisplayCapabilityBadgeStyle {
    case neutral
    case accent
    case warning

    var foregroundStyle: Color {
        switch self {
        case .neutral:
            .secondary
        case .accent:
            .accentColor
        case .warning:
            .orange
        }
    }
}

struct DisplayCapabilityBadge: Hashable {
    let title: String
    let systemImage: String
    let style: DisplayCapabilityBadgeStyle
}

struct DisplayMonitorItem: Identifiable, Hashable {
    let id: String
    let displayID: UInt32
    let title: String
    let subtitle: String
    let systemImage: String
    let isActive: Bool
    let isBuiltIn: Bool
    let badges: [DisplayCapabilityBadge]
    let managedDisplay: ManagedExternalDisplay?
    /// Connected but switched off: hidden by macOS, reachable only here.
    var isSwitchedOff = false
}

struct DisplayMonitorButton: View {
    let item: DisplayMonitorItem
    var isSelected = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                header
                subtitle
                badges
            }
            .frame(width: 132, alignment: .leading)
            .padding(8)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(buttonFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(buttonStroke, lineWidth: item.isActive || isSelected ? 1.35 : 1)
        }
        .opacity(item.isSwitchedOff && !isSelected && !isHovered ? 0.6 : 1)
        .onHover { isHovered = $0 }
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
        .displayPilotAnimation(.snappy(duration: 0.14), value: item.isActive)
        .accessibilityIdentifier("display-monitor-\(item.id)")
        .accessibilityLabel(item.title)
        .accessibilityValue(statusTitle)
        .accessibilityHint(item.subtitle)
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: item.systemImage)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 18)

            Text(item.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Spacer(minLength: 2)

            Image(systemName: statusSymbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(item.isActive ? .green : .secondary)
                .help(statusTitle)
        }
        .help(item.title)
    }

    private var statusSymbol: String {
        if item.isSwitchedOff { return "power" }
        return item.isActive ? "checkmark.circle.fill" : "minus.circle"
    }

    private var statusTitle: String {
        if item.isSwitchedOff {
            return L10n.string("popover.display.status.switchedOff", "Ausgeschaltet")
        }
        return item.isActive
            ? L10n.string("popover.display.status.active", "Aktiv")
            : L10n.string("popover.display.status.inactive", "Inaktiv")
    }

    private var subtitle: some View {
        Text(item.subtitle)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.68)
    }

    private var badges: some View {
        HStack(spacing: 4) {
            ForEach(item.badges, id: \.self) { badge in
                Image(systemName: badge.systemImage)
                    .font(.system(size: 10.5, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 18, height: 18)
                    .foregroundStyle(badge.style.foregroundStyle)
                    .background(badge.style.foregroundStyle.opacity(0.12), in: Circle())
                    .help(badge.title)
                    .accessibilityLabel(badge.title)
            }
        }
        .frame(height: 18, alignment: .leading)
    }

    private var buttonFill: some ShapeStyle {
        if isSelected {
            return AnyShapeStyle(Color.accentColor.opacity(isHovered ? 0.20 : 0.14))
        }

        if item.isActive {
            return AnyShapeStyle(.tint.opacity(isHovered ? 0.18 : 0.12))
        }

        if isHovered {
            return AnyShapeStyle(.primary.opacity(0.08))
        }

        return AnyShapeStyle(.thinMaterial)
    }

    private var buttonStroke: Color {
        if isSelected {
            return .accentColor.opacity(isHovered ? 0.95 : 0.78)
        }

        if item.isActive {
            return .accentColor.opacity(isHovered ? 0.9 : 0.65)
        }

        if isHovered {
            return .primary.opacity(0.28)
        }

        return .primary.opacity(0.12)
    }
}
