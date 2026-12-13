import AppKit
import SwiftUI

@MainActor
final class ScreenTextCaptureReviewPanelController {
    private let model = ScreenTextCaptureReviewModel()
    private let panel: ScreenTextCaptureReviewPanel
    private var continuation: CheckedContinuation<ScreenTextCaptureReviewAction, Never>?

    init() {
        panel = ScreenTextCaptureReviewPanel(
            contentRect: CGRect(x: 0, y: 0, width: 680, height: 430),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: ScreenTextCaptureReviewView(model: model))
        model.onAction = { [weak self] action in self?.finish(action) }
    }

    func present(
        text: String,
        lineCount: Int,
        isCodeResult: Bool,
        collections: [ClipboardCollection],
        selectedCollectionIDs: Set<String>
    ) async -> ScreenTextCaptureReviewAction {
        finish(.cancel)
        model.text = text
        model.detectedLineCount = max(lineCount, 1)
        model.isCodeResult = isCodeResult
        model.collections = collections
        model.selectedCollectionIDs = selectedCollectionIDs.intersection(Set(collections.map(\.id)))
        model.snippetName = Self.suggestedName(for: text)
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.cancel) }
        }
    }

    func cancel() {
        finish(.cancel)
    }

    private func finish(_ action: ScreenTextCaptureReviewAction) {
        guard let continuation else {
            panel.orderOut(nil)
            return
        }
        self.continuation = nil
        panel.orderOut(nil)
        continuation.resume(returning: action)
    }

    private static func suggestedName(for text: String) -> String {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let normalized = firstLine.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let fallback = L10n.string("extension.ocr.snippet.untitled", "Bildschirmtext")
        return normalized.isEmpty ? fallback : String(normalized.prefix(80))
    }
}

private final class ScreenTextCaptureReviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
