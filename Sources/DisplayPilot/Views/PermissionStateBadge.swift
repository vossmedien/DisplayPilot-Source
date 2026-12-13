import SwiftUI

struct PermissionStateBadge: View {
    let state: PermissionGrantState

    var body: some View {
        Text(state.title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .displayPilotAccessibleSurface(cornerRadius: 999)
            .fixedSize()
    }

    private var foregroundColor: Color {
        switch state {
        case .granted:
            .green
        case .missing:
            .orange
        case .needsApproval:
            .yellow
        case .systemManaged:
            .blue
        case .unknown:
            .secondary
        }
    }
}
