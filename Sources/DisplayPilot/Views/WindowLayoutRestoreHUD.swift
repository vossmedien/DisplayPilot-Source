import AppKit
import SwiftUI

/// Short, non-activating confirmation after an automatic topology restore.
/// It never asks for focus and never covers the restored windows.
@MainActor
final class WindowLayoutRestoreHUDController {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(outcome: WindowLayoutAutoRestoreOutcome) {
        let message = outcome.feedbackMessage
        let panel = existingOrCreatePanel()
        panel.contentView = NSHostingView(
            rootView: WindowLayoutRestoreHUDView(outcome: outcome, message: message)
        )
        let size = CGSize(width: 420, height: 54)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrame(
                CGRect(
                    x: visible.midX - size.width / 2,
                    y: visible.minY + 96,
                    width: size.width,
                    height: size.height
                ),
                display: true
            )
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue
            ]
        )
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2_800))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
        }
    }

    private func existingOrCreatePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        self.panel = panel
        return panel
    }
}

private struct WindowLayoutRestoreHUDView: View {
    let outcome: WindowLayoutAutoRestoreOutcome
    let message: String

    private var symbolName: String {
        switch outcome.status {
        case .restored: outcome.foundAllWindows ? "rectangle.3.group.fill" : "rectangle.3.group"
        case .permissionMissing: "lock.trianglebadge.exclamationmark"
        case .failed: "exclamationmark.triangle"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbolName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(outcome.status == .restored ? .primary : .secondary)
                .frame(width: 20)

            Text(message)
                .font(.callout)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 420, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.5)
        }
        .padding(3)
    }
}
