import CoreGraphics
import Foundation

actor NativeClipboardTextExpansionPoster: ClipboardTextExpansionPosting {
    private static let maximumReplacementBytes = 64 * 1_024

    func replaceKeyword(
        _ keyword: String,
        with replacement: String,
        cursorOffsetFromEnd: Int?,
        in _: ClipboardTextExpansionDestination
    ) async throws {
        guard replacement.utf8.count <= Self.maximumReplacementBytes else {
            throw ClipboardTextExpansionError.outputTooLarge
        }
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw ClipboardTextExpansionError.eventCreationFailed
        }

        let plan = ClipboardTextExpansionEventPlan.make(
            keyword: keyword,
            replacement: replacement,
            cursorOffsetFromEnd: cursorOffsetFromEnd
        )
        for (index, action) in plan.actions.enumerated() {
            try Task.checkCancellation()
            switch action {
            case .deleteBackward:
                try postKey(keyCode: 51, source: source)
            case .insert(let value):
                try postUnicode(value, source: source)
            case .moveLeft:
                try postKey(keyCode: 123, source: source)
            }
            if index.isMultiple(of: 32) { await Task.yield() }
        }
    }

    private func postKey(keyCode: CGKeyCode, source: CGEventSource) throws {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { throw ClipboardTextExpansionError.eventCreationFailed }
        markAndPost(down)
        markAndPost(up)
    }

    private func postUnicode(_ value: String, source: CGEventSource) throws {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        else { throw ClipboardTextExpansionError.eventCreationFailed }
        let utf16 = Array(value.utf16)
        utf16.withUnsafeBufferPointer { buffer in
            guard let address = buffer.baseAddress else { return }
            down.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: address)
            up.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: address)
        }
        markAndPost(down)
        markAndPost(up)
    }

    private func markAndPost(_ event: CGEvent) {
        event.setIntegerValueField(
            .eventSourceUserData,
            value: ClipboardTextExpansionKeyboardService.syntheticEventMarker
        )
        event.post(tap: .cghidEventTap)
    }
}
