import AppKit
import SwiftUI

private struct ClipboardCutConfirmationContent: Equatable {
    let title: String
    let detail: String?
    let systemImage: String
    let tint: Color

    static func make(for kind: ClipboardCutConfirmationRequest.Kind) -> Self {
        switch kind {
        case .clipboard:
            Self(
                title: L10n.string(
                    "clipboard.cutFeedback.clipboard.title",
                    "⌘X · In Zwischenablage"
                ),
                detail: nil,
                systemImage: "scissors",
                tint: .secondary
            )
        case .finderArmed:
            Self(
                title: L10n.string(
                    "clipboard.cutFeedback.finder.title",
                    "Zum Verschieben bereit"
                ),
                detail: L10n.string(
                    "clipboard.cutFeedback.finder.detail",
                    "Im Zielordner ⌘V"
                ),
                systemImage: "scissors",
                tint: .secondary
            )
        case .vaultStored:
            Self(
                title: L10n.string("clipboard.vault.capture.notice", "Im geschützten Tresor gespeichert"),
                detail: nil,
                systemImage: "lock.shield.fill",
                tint: Color(red: 0.33, green: 0.84, blue: 0.55)
            )
        case .vaultFull:
            Self(
                title: L10n.string(
                    "clipboard.vault.capture.full",
                    "Tresor voll mit eigenen Einträgen – nicht geschützt"
                ),
                detail: nil,
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange
            )
        }
    }
}

@MainActor
private final class ClipboardCutConfirmationModel: ObservableObject {
    @Published var content = ClipboardCutConfirmationContent.make(for: .clipboard)
    @Published var isPresented = false
}

private struct ClipboardCutConfirmationView: View {
    @ObservedObject var model: ClipboardCutConfirmationModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.content.systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(model.content.tint)
                .symbolEffect(.bounce, value: model.isPresented)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.content.title)
                    .font(.body)
                    .lineLimit(1)
                if let detail = model.content.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(minWidth: 250, minHeight: 48)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay { Capsule().stroke(.white.opacity(0.14), lineWidth: 1) }
        .scaleEffect(model.isPresented ? 1 : 0.92, anchor: .bottom)
        .offset(y: model.isPresented ? 0 : 10)
        .opacity(model.isPresented ? 1 : 0)
        .animation(.spring(response: 0.44, dampingFraction: 0.78), value: model.isPresented)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        [model.content.title, model.content.detail].compactMap { $0 }.joined(separator: ". ")
    }
}

@MainActor
final class ClipboardCutConfirmationPanelController {
    private let model = ClipboardCutConfirmationModel()
    private let panel: ClipboardCutConfirmationPanel
    private var dismissTask: Task<Void, Never>?
    private var presentationID = UUID()
    private(set) var isShowing = false

    init() {
        panel = ClipboardCutConfirmationPanel(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 56),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.alphaValue = 0
        panel.contentView = NSHostingView(rootView: ClipboardCutConfirmationView(model: model))
    }

    func show(_ request: ClipboardCutConfirmationRequest, on screen: NSScreen) {
        dismissTask?.cancel()
        isShowing = true
        let id = UUID()
        presentationID = id
        model.content = .make(for: request.kind)
        model.isPresented = false
        let width: CGFloat = request.kind == .clipboard ? 270 : 300
        let height: CGFloat = request.kind == .finderArmed ? 58 : 52
        let visible = screen.visibleFrame
        panel.setFrame(
            CGRect(
                x: visible.midX - width / 2,
                y: visible.minY + 24,
                width: width,
                height: height
            ),
            display: true
        )
        panel.setAccessibilityLabel(model.content.title)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        // The vault notice is a confirmation of a protected action; it stays up
        // long enough to read instead of the quick cut acknowledgement.
        let visibleFor: Duration = request.kind == .vaultStored
            ? .seconds(2.6)
            : (request.kind == .vaultFull ? .seconds(3.4) : .seconds(1.4))
        dismissTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled, presentationID == id else { return }
            model.isPresented = true
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
            do { try await Task.sleep(for: visibleFor) } catch { return }
            guard !Task.isCancelled, presentationID == id else { return }
            hide()
        }
    }

    /// Finder and capture monitors call this many times per second while no
    /// notice is up. Only a visible notice may start the fade-out animation.
    @discardableResult
    func hide() -> Bool {
        guard isShowing else { return false }
        isShowing = false
        dismissTask?.cancel()
        dismissTask = nil
        let id = UUID()
        presentationID = id
        model.isPresented = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.presentationID == id else { return }
                self.panel.orderOut(nil)
            }
        }
        return true
    }
}

private final class ClipboardCutConfirmationPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
