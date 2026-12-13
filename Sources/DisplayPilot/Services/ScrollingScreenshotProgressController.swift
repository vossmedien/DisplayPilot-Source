import AppKit
import SwiftUI

@MainActor
final class ScrollingScreenshotProgressModel: ObservableObject {
    @Published var frame = 1
    @Published var maximum = 20
    var onCancel: (() -> Void)?
}

struct ScrollingScreenshotProgressView: View {
    @ObservedObject var model: ScrollingScreenshotProgressModel

    var body: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("screenshot.scrolling.progress.title", "Scrolling-Screenshot läuft"))
                    .font(.headline)
                Text(L10n.format(
                    "screenshot.scrolling.progress.detail",
                    "Bild %d von maximal %d · die Zielansicht wird seitenweise bewegt",
                    model.frame,
                    model.maximum
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L10n.string("common.cancel", "Abbrechen"), role: .destructive) {
                model.onCancel?()
            }
        }
        .padding(14)
        .frame(width: 520)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.2)) }
        .shadow(radius: 18, y: 8)
    }
}

@MainActor
final class ScrollingScreenshotProgressController {
    private let model = ScrollingScreenshotProgressModel()
    private var panel: NSPanel?

    func show(onCancel: @escaping () -> Void) {
        model.frame = 1
        model.maximum = 20
        model.onCancel = onCancel
        let panel = existingOrCreatePanel()
        panel.contentView = NSHostingView(rootView: ScrollingScreenshotProgressView(model: model))
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1_200, height: 800)
        panel.setFrameOrigin(CGPoint(x: visible.midX - 260, y: visible.maxY - 100))
        panel.orderFrontRegardless()
    }

    func update(frame: Int, maximum: Int) {
        model.frame = frame
        model.maximum = maximum
    }

    func hide() {
        panel?.orderOut(nil)
        model.onCancel = nil
    }

    private func existingOrCreatePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 76),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        self.panel = panel
        return panel
    }
}
