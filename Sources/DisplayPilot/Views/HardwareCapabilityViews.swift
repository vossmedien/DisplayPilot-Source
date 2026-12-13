import SwiftUI

enum HardwareControlSummaryStyle {
    case regular
    case compact
}

struct HardwareControlSummaryGrid: View {
    let device: DisplayHardwareDevice?
    let fallback: (DisplayCapability) -> DisplayHardwareCapability
    var kinds = HardwareControlSummary.defaultKinds
    var minimumWidth: CGFloat = 132
    var style: HardwareControlSummaryStyle = .regular

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: 6)],
            alignment: .leading,
            spacing: 6
        ) {
            ForEach(summaryCapabilities) { capability in
                HardwareControlSummaryPill(capability: capability, style: style)
            }
        }
    }

    private var summaryCapabilities: [DisplayHardwareCapability] {
        HardwareControlSummary.capabilities(device: device, fallback: fallback, kinds: kinds)
    }
}

struct HardwareControlSummaryPill: View {
    let capability: DisplayHardwareCapability
    var style: HardwareControlSummaryStyle = .regular

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbolName)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(stateColor)
                .frame(width: 14)

            VStack(alignment: .leading, spacing: 1) {
                Text(capability.kind.title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                Text(detailText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(stateColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .help(capability.detail)
    }

    private var symbolName: String {
        switch capability.kind {
        case .brightness:
            "sun.max"
        case .inputSwitching:
            "cable.connector"
        case .power:
            "powerplug"
        case .volume:
            "speaker.wave.2"
        default:
            "checkmark.circle"
        }
    }

    private var detailText: String {
        switch style {
        case .regular:
            "\(capability.state.title) · \(capability.backend.title)"
        case .compact:
            capability.backend.title
        }
    }

    private var stateColor: Color {
        switch capability.state {
        case .supported:
            .green
        case .experimental:
            .orange
        case .unsupported, .unavailable:
            .secondary
        case .unknown:
            .secondary
        }
    }
}

struct HardwareCapabilityBadge: View {
    let capability: DisplayHardwareCapability

    var body: some View {
        Text(capability.kind.title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(foregroundStyle)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .help("\(capability.kind.title): \(capability.state.title) · \(capability.backend.title) · \(capability.detail)")
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(backgroundStyle, in: Capsule())
    }

    private var foregroundStyle: Color {
        switch capability.state {
        case .supported:
            .green
        case .experimental:
            .orange
        case .unsupported, .unavailable:
            .secondary
        case .unknown:
            .secondary
        }
    }

    private var backgroundStyle: AnyShapeStyle {
        switch capability.state {
        case .supported:
            AnyShapeStyle(.green.opacity(0.14))
        case .experimental:
            AnyShapeStyle(.orange.opacity(0.14))
        case .unsupported, .unavailable:
            AnyShapeStyle(.secondary.opacity(0.10))
        case .unknown:
            AnyShapeStyle(.thinMaterial)
        }
    }
}
