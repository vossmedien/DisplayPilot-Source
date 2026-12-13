@preconcurrency import ScreenCaptureKit
import AppKit
import Foundation

extension RecorderContentPicker {
    static func disambiguatedFallbackChoices(
        _ choices: [RecorderNativeFallbackChoice]
    ) -> [RecorderNativeFallbackChoice] {
        let titleCounts = Dictionary(grouping: choices, by: \.title).mapValues(\.count)
        return choices.map { choice in
            guard titleCounts[choice.title, default: 0] > 1 else { return choice }
            return RecorderNativeFallbackChoice(
                contentID: choice.contentID,
                title: L10n.format(
                    "recorder.picker.fallback.window.duplicate",
                    "%@ — Fenster %u",
                    choice.title,
                    choice.contentID
                )
            )
        }
    }

    func fallbackWindowTitle(_ window: SCWindow) -> String {
        let application = window.owningApplication?.applicationName
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let components = [application, title].filter { !$0.isEmpty }
        return components.isEmpty
            ? L10n.format("recorder.picker.fallback.window.untitled", "Fenster %u", window.windowID)
            : components.joined(separator: " — ")
    }

    func fallbackChoice(
        title: String,
        detail: String,
        choices: [RecorderNativeFallbackChoice]
    ) -> UInt32? {
        guard !choices.isEmpty else { return nil }
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 520, height: 28), pullsDown: false)
        popup.addItems(withTitles: choices.map(\.title))
        for (item, choice) in zip(popup.itemArray, choices) {
            item.representedObject = NSNumber(value: choice.contentID)
        }
        popup.selectItem(at: 0)
        popup.setAccessibilityLabel(title)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = detail
        alert.accessoryView = popup
        alert.addButton(withTitle: L10n.string("common.select", "Auswählen"))
        alert.addButton(withTitle: L10n.string("common.cancel", "Abbrechen"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return Self.fallbackContentID(from: popup)
    }

    static func fallbackContentID(from popup: NSPopUpButton) -> UInt32? {
        guard let selectedContentID = popup.selectedItem?.representedObject as? NSNumber else {
            return nil
        }
        return selectedContentID.uint32Value
    }
}
