import SwiftUI

struct HardwareControlWriteStatusLine: View {
    let status: HardwareControlWriteStatus?

    var body: some View {
        if let status, status.isVisible {
            Label(status.summary, systemImage: symbolName(for: status))
                .font(.caption2)
                .foregroundStyle(color(for: status))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func symbolName(for status: HardwareControlWriteStatus) -> String {
        if status.error != nil {
            return "exclamationmark.triangle"
        }

        if status.hasConfirmedMismatch {
            return "exclamationmark.circle"
        }

        return status.isWorking ? "hourglass" : "checkmark.circle"
    }

    private func color(for status: HardwareControlWriteStatus) -> Color {
        if status.error != nil {
            return .red
        }

        return status.hasConfirmedMismatch ? .orange : .secondary
    }
}
