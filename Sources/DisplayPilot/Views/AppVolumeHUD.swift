import AppKit
import SwiftUI

/// A brief, non-activating level hint after ⌥⇧ + volume keys. It never takes
/// focus, ignores the mouse and hides itself.
@MainActor
final class AppVolumeHUDController {
    static let shared = AppVolumeHUDController()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ entry: AppVolumeEntry, maximumLevel: Double) {
        let panel = existingOrCreatePanel()
        panel.contentView = NSHostingView(rootView: AppVolumeHUDView(entry: entry, maximumLevel: maximumLevel))
        let size = CGSize(width: 300, height: 64)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrame(CGRect(x: visible.midX - size.width / 2, y: visible.minY + 96, width: size.width, height: size.height), display: true)
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [.announcement: AppVolumeHUDView.announcement(for: entry), .priority: NSAccessibilityPriorityLevel.medium.rawValue]
        )
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1_200))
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

private struct AppVolumeHUDView: View {
    let entry: AppVolumeEntry
    let maximumLevel: Double

    static func announcement(for entry: AppVolumeEntry) -> String {
        entry.isMuted
            ? L10n.format("appVolume.hud.mutedSpoken", "%@ stumm", entry.name)
            : L10n.format("appVolume.hud.levelSpoken", "%@ %d Prozent", entry.name, Int((entry.level * 100).rounded()))
    }

    var body: some View {
        HStack(spacing: 12) {
            AppIconView(bundleIdentifier: entry.bundleIdentifier, size: 30, fallbackSystemImage: "app")
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.name).font(.callout.weight(.medium)).lineLimit(1)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule()
                            .fill(entry.isMuted ? Color.secondary : Color.accentColor)
                            .frame(width: proxy.size.width * CGFloat(entry.isMuted ? 0 : min(entry.level / max(maximumLevel, 1), 1)))
                    }
                }
                .frame(height: 5)
            }
            Image(systemName: entry.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .foregroundStyle(.secondary)
            Text(entry.isMuted
                ? L10n.string("appVolume.muted", "Stumm")
                : L10n.format("appVolume.percent", "%d %%", Int((entry.level * 100).rounded())))
                .font(.callout.monospacedDigit())
                .frame(minWidth: 44, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A solid material keeps the hint legible over any window; a pure
        // glass effect on a transparent panel was nearly invisible on dark UI.
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}
