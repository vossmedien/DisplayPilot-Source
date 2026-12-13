import AppKit
import SwiftUI

@MainActor
final class ClipboardAgentConsentPresenter {
    enum Decision { case deny, once, session }
    private var panel: NSPanel?
    private var completion: ((Decision) -> Void)?
    private var timeout: Task<Void, Never>?

    func request(title: String, detail: String, allowsSession: Bool) async -> Decision {
        guard panel == nil else { return .deny }
        return await withCheckedContinuation { continuation in
            completion = { continuation.resume(returning: $0) }
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 320),
                styleMask: [.titled], backing: .buffered, defer: false
            )
            panel.title = L10n.agent("agent.title", "Agent-Zugriff")
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.contentView = NSHostingView(rootView: ClipboardAgentConsentView(
                title: title, detail: detail, allowsSession: allowsSession,
                finish: { [weak self] in self?.finish($0) }
            ))
            panel.center()
            self.panel = panel
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                self?.finish(.deny)
            }
        }
    }

    func cancel() { finish(.deny) }

    private func finish(_ decision: Decision) {
        timeout?.cancel()
        timeout = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        let callback = completion
        completion = nil
        callback?(decision)
    }
}

private struct ClipboardAgentConsentView: View {
    let title: String
    let detail: String
    let allowsSession: Bool
    let finish: (ClipboardAgentConsentPresenter.Decision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(title, systemImage: "lock.shield")
                .font(.title3.weight(.semibold))
            ScrollView { Text(detail).frame(maxWidth: .infinity, alignment: .leading) }
            Spacer(minLength: 0)
            HStack {
                Button(L10n.agent("agent.deny", "Ablehnen")) { finish(.deny) }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("clipboard-agent-deny")
                Spacer()
                if allowsSession {
                    Button(L10n.agent("agent.session", "Für 15 Minuten")) { finish(.session) }
                        .accessibilityIdentifier("clipboard-agent-allow-session")
                }
                Button(L10n.agent("agent.once", "Einmal erlauben")) { finish(.once) }
                    .accessibilityIdentifier("clipboard-agent-allow-once")
            }
        }
        .padding(22)
    }
}
