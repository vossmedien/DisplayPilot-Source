import AppKit
import SwiftUI

struct HotKeyRecorder: NSViewRepresentable {
    @Environment(\.featureCenterTextSize) private var textSize
    @Binding var shortcut: AppHotKey

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton(frame: .zero)
        button.onShortcutChange = { newShortcut in
            shortcut = newShortcut
        }
        return button
    }

    func updateNSView(_ nsView: RecorderButton, context: Context) {
        nsView.shortcut = shortcut
        nsView.setTextSize(textSize)
    }
}

final class RecorderButton: NSButton {
    var onShortcutChange: ((AppHotKey) -> Void)?
    private var localKeyMonitor: Any?

    var shortcut: AppHotKey = .defaultDisplayToggle {
        didSet {
            if !isRecording {
                title = shortcut.displayTitle
            }
        }
    }

    private(set) var isRecording = false {
        didSet {
            title = isRecording ? L10n.string("hotkey.recorder.recording", "Tastenkombi drücken") : shortcut.displayTitle
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        controlSize = .regular
        font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        title = shortcut.displayTitle
        target = self
        action = #selector(startRecording)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func setTextSize(_ size: FeatureCenterTextSize) {
        bezelStyle = size == .standard ? .push : .flexiblePush
        let updatedFont = NSFont.monospacedSystemFont(
            ofSize: NSFont.systemFontSize * size.scale, weight: .medium
        )
        guard font != updatedFont else { return }
        font = updatedFont
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if let font, font.pointSize > NSFont.systemFontSize {
            size.height = max(size.height, ceil(font.ascender - font.descender + font.leading) + 12)
        }
        return size
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func keyDown(with event: NSEvent) {
        guard consumeRecorderEvent(event) else {
            super.keyDown(with: event)
            return
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if consumeRecorderEvent(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func resignFirstResponder() -> Bool {
        finishRecording()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            finishRecording()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc func startRecording() {
        guard let window, window.makeFirstResponder(self) else {
            return
        }
        isRecording = true
        installLocalKeyMonitor()
    }

    private func consumeRecorderEvent(_ event: NSEvent) -> Bool {
        guard isRecording else {
            return false
        }

        if event.keyCode == 53 {
            finishRecording()
            return true
        }

        guard let newShortcut = AppHotKey.from(event: event) else {
            NSSound.beep()
            return true
        }

        shortcut = newShortcut.normalized()
        onShortcutChange?(shortcut)
        finishRecording()
        return true
    }

    private func installLocalKeyMonitor() {
        guard localKeyMonitor == nil else {
            return
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecording else {
                return event
            }
            guard self.window?.firstResponder === self else {
                self.finishRecording()
                return event
            }
            _ = self.consumeRecorderEvent(event)
            return nil
        }
    }

    private func finishRecording() {
        isRecording = false
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}
