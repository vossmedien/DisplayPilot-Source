import AppKit
import SwiftUI

struct ScreenTextCaptureToastContent: Equatable, Sendable {
    let title: String
    let preview: String
    let detail: String
    let isSensitive: Bool
    var isFailure = false

    static func failure(title: String, message: String) -> ScreenTextCaptureToastContent {
        ScreenTextCaptureToastContent(
            title: title, preview: message, detail: "", isSensitive: false, isFailure: true
        )
    }

    static func notice(title: String, message: String) -> ScreenTextCaptureToastContent {
        ScreenTextCaptureToastContent(title: title, preview: message, detail: "", isSensitive: false)
    }

    static func make(text: String, characterCount: Int, isSensitive: Bool) -> ScreenTextCaptureToastContent {
        if isSensitive {
            return ScreenTextCaptureToastContent(
                title: L10n.string("extension.ocr.toast.title", "In die Zwischenablage kopiert"),
                preview: L10n.string(
                    "extension.ocr.toast.sensitivePreview",
                    "Vorschau aus Datenschutzgründen ausgeblendet."
                ),
                detail: Self.characterCountTitle(characterCount),
                isSensitive: true
            )
        }

        let collapsed = text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return ScreenTextCaptureToastContent(
            title: L10n.string("extension.ocr.toast.title", "In die Zwischenablage kopiert"),
            preview: String(collapsed.prefix(180)),
            detail: Self.characterCountTitle(characterCount),
            isSensitive: false
        )
    }

    private static func characterCountTitle(_ characterCount: Int) -> String {
        L10n.plural(
            "extension.ocr.toast.detail",
            count: max(characterCount, 0),
            zero: "Keine Zeichen",
            one: "Ein Zeichen",
            other: "%d Zeichen"
        )
    }
}

@MainActor
private final class ScreenTextCaptureToastModel: ObservableObject {
    @Published private(set) var content = ScreenTextCaptureToastContent.make(
        text: "",
        characterCount: 0,
        isSensitive: false
    )

    func showFailure(title: String, message: String) {
        content = .failure(title: title, message: message)
    }

    func showNotice(title: String, message: String) {
        content = .notice(title: title, message: message)
    }

    func update(text: String, characterCount: Int, isSensitive: Bool) {
        content = ScreenTextCaptureToastContent.make(
            text: text,
            characterCount: characterCount,
            isSensitive: isSensitive
        )
    }
}

private struct ScreenTextCaptureToastView: View {
    @ObservedObject var model: ScreenTextCaptureToastModel

    var body: some View {
        let content = model.content
        HStack(spacing: 12) {
            Image(systemName: content.isFailure ? "exclamationmark.triangle.fill"
                : content.isSensitive ? "lock.shield.fill" : "checkmark.circle.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(content.isFailure || content.isSensitive
                    ? AnyShapeStyle(.orange) : AnyShapeStyle(.green))
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(content.title)
                        .font(.subheadline.weight(.semibold))
                    Text(content.detail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text(content.preview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 15)
        .frame(width: 480, height: 84)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.white.opacity(0.16), lineWidth: 1)
        }
        .environment(\.colorScheme, .dark)
    }
}

@MainActor
final class ScreenTextCaptureToastPanelController {
    private let model = ScreenTextCaptureToastModel()
    private let panel: NSPanel
    private var dismissTask: Task<Void, Never>?

    init() {
        panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 480, height: 84),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.setAccessibilityLabel(L10n.string("extension.ocr.toast.accessibility", "Kopierbestätigung"))
        panel.contentView = NSHostingView(rootView: ScreenTextCaptureToastView(model: model))
    }

    func show(text: String, characterCount: Int, isSensitive: Bool) {
        model.update(text: text, characterCount: characterCount, isSensitive: isSensitive)
        present(for: 2.6, label: L10n.string("extension.ocr.toast.accessibility", "Kopierbestätigung"))
    }

    func showFailure(title: String, message: String) {
        model.showFailure(title: title, message: message)
        present(for: 6, label: "\(title). \(message)")
    }

    func showNotice(title: String, message: String) {
        model.showNotice(title: title, message: message)
        present(for: 2, label: "\(title). \(message)")
    }

    func announce(_ text: String) {
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    private func present(for seconds: Double, label: String) {
        dismissTask?.cancel()
        panel.setAccessibilityLabel(label)
        positionPanel()
        panel.orderFrontRegardless()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func cancel() {
        hide()
    }

    private func hide() {
        dismissTask?.cancel()
        dismissTask = nil
        panel.orderOut(nil)
    }

    private func positionPanel() {
        let cursor = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1_440, height: 900)
        panel.setFrameOrigin(CGPoint(
            x: visibleFrame.midX - panel.frame.width / 2,
            y: visibleFrame.minY + 24
        ))
    }
}
