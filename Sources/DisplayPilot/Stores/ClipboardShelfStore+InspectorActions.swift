import AppKit
import Foundation
import ImageIO

@MainActor
extension ClipboardShelfStore {
    func revealSourceFile(itemID: String) {
        guard !isSessionSecuritySuspended,
              let item = rawItemsByID[itemID],
              let url = firstFileURL(in: item)
        else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func fullInspectorText(itemID: String) async -> String? {
        guard !isSessionSecuritySuspended else { return nil }
        let generation = presentationGeneration
        if let record = protectedRecordsByCellID[itemID], isProtectedVaultUnlocked {
            return record.text
        }
        if let snippet = snippetsByCellID[itemID] { return snippet.template }
        guard let item = rawItemsByID[itemID] else { return nil }
        let text = await textExtractor.text(from: item)
        guard inspectorReadIsCurrent(generation, protected: false) else { return nil }
        return text
    }

    func rawInspectorItem(itemID: String) -> ClipboardItem? {
        guard !isSessionSecuritySuspended else { return nil }
        if let record = protectedRecordsByCellID[itemID], isProtectedVaultUnlocked {
            return protectedClipboardItem(from: record)
        }
        return rawItemsByID[itemID]
    }

    func localVideoPreviewURL(itemID: String) -> URL? {
        guard !isSessionSecuritySuspended, let item = rawItemsByID[itemID] else { return nil }
        return ClipboardVisualPreviewSourceResolver().videoURL(for: item)
    }

    func fullInspectorImage(itemID: String) async -> CGImage? {
        guard !isSessionSecuritySuspended else { return nil }
        let generation = presentationGeneration
        let isProtected = ClipboardShelfEntryIdentifier.isProtected(itemID)
        guard let item = rawInspectorItem(itemID: itemID),
              let data = item.representations.first(where: { $0.kind == .image })?.data
        else { return nil }
        let decodeTask: Task<CGImage?, Never> = Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        let image = await decodeTask.value
        guard inspectorReadIsCurrent(generation, protected: isProtected) else { return nil }
        return image
    }

    func copyGeneratedText(_ text: String, title: String) {
        let limited = String(text.prefix(1_000_000))
        guard !limited.isEmpty,
              !isSessionSecuritySuspended,
              let token = beginTrackedAction()
        else { return }
        let now = Date()
        let item = ClipboardItem(
            kind: .text,
            representations: [ClipboardRepresentation(
                typeIdentifier: "public.utf8-plain-text",
                kind: .plainText,
                data: Data(limited.utf8)
            )],
            source: ClipboardSource(
                bundleIdentifier: Bundle.main.bundleIdentifier,
                applicationName: "DisplayPilot",
                deviceIdentifier: settingsStore.localDevice.identifier,
                deviceName: settingsStore.localDevice.name,
                workspaceIdentifier: nil,
                projectIdentifier: nil,
                confidence: .exact
            ),
            occurredAt: now,
            observedAt: now,
            sequence: 0,
            title: title,
            classifications: [.text]
        )
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                try await self.pasteService.copyGenerated(item, asPlainText: true)
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.copied)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error("Clipboard inspector copy failed without content disclosure")
            }
        }
        bindActionTask(task, to: token)
    }

    func copyInspectorSelection(_ text: String, title: String, itemID: String) {
        if ClipboardShelfEntryIdentifier.isProtected(itemID) {
            guard !isSessionSecuritySuspended,
                  isProtectedVaultUnlocked,
                  let record = protectedRecordsByCellID[itemID]
            else { return }
            let limited = String(text.prefix(1_000_000))
            guard !limited.isEmpty else { return }
            var item = protectedClipboardItem(from: record)
            guard let textIndex = item.representations.firstIndex(where: { $0.kind == .plainText }) else {
                return
            }
            guard let token = beginTrackedAction() else { return }
            item.representations[textIndex].data = Data(limited.utf8)
            item.title = title
            let task = Task { [weak self] in
                guard let self else { return }
                defer { self.finishTrackedAction(token) }
                do {
                    guard self.isTrackedActionCurrent(token),
                          self.isProtectedVaultUnlocked,
                          self.protectedRecordsByCellID[itemID] != nil
                    else { return }
                    try await self.pasteService.copyOnly(item, asPlainText: true)
                    guard self.isTrackedActionCurrent(token), self.isProtectedVaultUnlocked else { return }
                    self.showNotice(.copied)
                } catch {
                    guard self.isTrackedActionCurrent(token) else { return }
                    self.showNotice(.actionFailed)
                    DisplayPilotLog.clipboard.error(
                        "Protected clipboard inspector copy failed without content disclosure"
                    )
                }
            }
            bindActionTask(task, to: token)
            return
        }
        copyGeneratedText(text, title: title)
    }

    func containsEntry(_ itemID: String) -> Bool {
        rawItemsByID[itemID] != nil
            || snippetsByCellID[itemID] != nil
            || protectedRecordsByCellID[itemID] != nil
    }

    private func firstFileURL(in item: ClipboardItem) -> URL? {
        for representation in item.representations where representation.kind == .fileURLs {
            guard let value = representation.stringValue else { continue }
            for line in value.split(whereSeparator: \.isNewline) {
                let text = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                if let url = URL(string: text), url.isFileURL { return url }
                return URL(fileURLWithPath: text)
            }
        }
        return nil
    }

    private func inspectorReadIsCurrent(_ generation: Int, protected: Bool) -> Bool {
        !Task.isCancelled
            && !isSessionSecuritySuspended
            && isPresented
            && runtimeAccessProvider(.clipboardShelf)
            && presentationGeneration == generation
            && (!protected || isProtectedVaultUnlocked)
    }
}
