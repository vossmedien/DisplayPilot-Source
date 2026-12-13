import AppKit
import SwiftUI

struct ClipboardInspectorSelectableTextView: NSViewRepresentable {
    let text: String
    let onCopySelection: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let textView = ClipboardInspectorNSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = .preferredFont(forTextStyle: .body)
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.copySelection = onCopySelection
        textView.setAccessibilityIdentifier("clipboard.shelf.inspector.text")
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ClipboardInspectorNSTextView else { return }
        if textView.string != text {
            textView.string = text
            textView.setSelectedRange(NSRange(location: 0, length: 0))
        }
        textView.copySelection = onCopySelection
        guard !context.coordinator.didRequestFirstResponder else { return }
        let coordinator = context.coordinator
        DispatchQueue.main.async { [weak textView] in
            guard let textView else { return }
            _ = coordinator.requestFirstResponder(for: textView)
        }
    }

    @MainActor
    final class Coordinator {
        var didRequestFirstResponder = false

        @discardableResult
        func requestFirstResponder(for textView: ClipboardInspectorNSTextView) -> Bool {
            guard !didRequestFirstResponder,
                  let window = textView.window,
                  window.makeFirstResponder(textView)
            else { return false }
            didRequestFirstResponder = true
            return true
        }
    }
}

final class ClipboardInspectorNSTextView: NSTextView {
    var copySelection: ((String) -> Void)?

    override func copy(_ sender: Any?) {
        let range = selectedRange()
        guard range.length > 0,
              range.location != NSNotFound,
              NSMaxRange(range) <= (string as NSString).length
        else { return }
        copySelection?((string as NSString).substring(with: range))
    }
}
