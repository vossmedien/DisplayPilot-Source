import SwiftUI

struct ExtensionRuntimeBadge: View {
    let state: DisplayPilotExtensionRuntimeState

    var body: some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
            .fixedSize()
    }

    private var title: String {
        switch state {
        case .inactive: L10n.string("extension.state.inactive", "Aus")
        case .starting: L10n.string("extension.state.starting", "Startet")
        case .active: L10n.string("extension.state.active", "Aktiv")
        case .permissionMissing: L10n.string("extension.state.permission", "Recht fehlt")
        case .failed(let code):
            code == "command-x-running"
                ? L10n.string("extension.state.conflict", "Konflikt")
                : L10n.string("extension.state.failed", "Fehler")
        }
    }

    private var color: Color {
        switch state {
        case .active: .green
        case .starting: .blue
        case .permissionMissing: .orange
        case .failed(let code): code == "command-x-running" ? .orange : .red
        case .inactive: .secondary
        }
    }
}
