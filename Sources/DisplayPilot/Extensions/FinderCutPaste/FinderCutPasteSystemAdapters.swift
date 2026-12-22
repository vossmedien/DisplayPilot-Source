import AppKit
import CoreGraphics
import Foundation

protocol FinderCutPastePasteboardReading: Sendable {
    func snapshot() -> FinderCutPastePasteboardSnapshot
}

final class NativeFinderCutPastePasteboardReader:
    FinderCutPastePasteboardReading,
    @unchecked Sendable
{
    private let pasteboard: NSPasteboard
    private let digester: FinderCutPasteSessionDigester

    init(
        pasteboard: NSPasteboard = .general,
        digester: FinderCutPasteSessionDigester = FinderCutPasteSessionDigester()
    ) {
        self.pasteboard = pasteboard
        self.digester = digester
    }

    func snapshot() -> FinderCutPastePasteboardSnapshot {
        return FinderCutPastePasteboardSnapshot(
            changeCount: pasteboard.changeCount,
            fileSetDigest: digester.fileSetDigest(urls: orderedFileURLs())
        )
    }

    private func orderedFileURLs() -> [URL] {
        let legacyType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        var urls: [URL] = []
        for item in pasteboard.pasteboardItems ?? [] {
            if let value = item.string(forType: .fileURL), let url = URL(string: value) {
                urls.append(url)
                continue
            }
            if let values = item.propertyList(forType: legacyType) as? [String] {
                urls.append(contentsOf: values.map { URL(fileURLWithPath: $0) })
                continue
            }
            if let value = item.string(forType: .URL),
               let url = URL(string: value),
               url.isFileURL {
                urls.append(url)
            }
        }
        return urls
    }
}

protocol FinderCutPasteShortcutPosting: Sendable {
    func postCopy() throws
    func postMove() throws
    func postPassthrough(keyCode: CGKeyCode, flags: CGEventFlags) throws
}

enum FinderCutPasteEventPostingError: Error {
    case eventCreationFailed
}

struct NativeFinderCutPasteShortcutPoster: FinderCutPasteShortcutPosting {
    func postCopy() throws {
        try post(keyCode: FinderCutPasteEventClassifier.keyC, flags: .maskCommand)
    }

    func postMove() throws {
        try post(keyCode: FinderCutPasteEventClassifier.keyV, flags: [.maskCommand, .maskAlternate])
    }

    func postPassthrough(keyCode: CGKeyCode, flags: CGEventFlags) throws {
        try post(keyCode: keyCode, flags: flags)
    }

    private func post(keyCode: CGKeyCode, flags: CGEventFlags) throws {
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { throw FinderCutPasteEventPostingError.eventCreationFailed }
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(
                .eventSourceUserData,
                value: FinderCutPasteEventTapService.syntheticEventMarker
            )
            event.post(tap: .cghidEventTap)
        }
    }
}

enum FinderCutPasteConflictPolicy {
    static let commandXBundleIdentifier = "com.sindresorhus.Command-X"

    static func blockingBundleIdentifier(in runningBundleIdentifiers: Set<String>) -> String? {
        runningBundleIdentifiers.contains(commandXBundleIdentifier)
            ? commandXBundleIdentifier
            : nil
    }
}

protocol FinderCutPasteConflictChecking: Sendable {
    @MainActor
    func conflictingBundleIdentifier() -> String?
}

struct NativeFinderCutPasteConflictChecker: FinderCutPasteConflictChecking {
    @MainActor
    func conflictingBundleIdentifier() -> String? {
        let identifiers = Set(NSWorkspace.shared.runningApplications.compactMap { application in
            application.isTerminated ? nil : application.bundleIdentifier
        })
        return FinderCutPasteConflictPolicy.blockingBundleIdentifier(in: identifiers)
    }
}
