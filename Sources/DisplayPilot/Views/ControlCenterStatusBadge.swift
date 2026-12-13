import SwiftUI

enum ControlCenterStatusStyle {
    case neutral
    case accent
    case success
    case warning

    var foregroundStyle: Color {
        switch self {
        case .neutral:
            .secondary
        case .accent:
            .accentColor
        case .success:
            .green
        case .warning:
            .orange
        }
    }

    var fillOpacity: Double {
        switch self {
        case .neutral:
            0.05
        case .accent, .success, .warning:
            0.13
        }
    }
}

struct ControlCenterStatusBadge: View {
    let title: String
    let systemImage: String
    let style: ControlCenterStatusStyle

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .foregroundStyle(style.foregroundStyle)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(style.foregroundStyle.opacity(style.fillOpacity), in: Capsule())
            .overlay {
                Capsule()
                    .stroke(style.foregroundStyle.opacity(0.22), lineWidth: 1)
            }
            .accessibilityLabel(title)
    }
}
