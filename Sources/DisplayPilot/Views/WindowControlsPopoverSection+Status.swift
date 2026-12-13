import SwiftUI

extension WindowControlsPopoverSection {
    @ViewBuilder
    var statusMessages: some View {
        if let message = windowRecoveryStore.lastMessage {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if let error = windowRecoveryStore.lastError {
            StatusMessageView(message: error, style: .error)
        }

        if let message = windowLayoutStore.lastMessage {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if let error = windowLayoutStore.lastError {
            StatusMessageView(message: error, style: .error)
        }
    }
}
