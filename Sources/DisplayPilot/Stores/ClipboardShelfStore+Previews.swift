import Foundation

extension ClipboardShelfStore {
    func schedulePreviews(for items: [ClipboardItem]) {
        previewTask?.cancel()
        visiblePreviewTasks.values.forEach { $0.cancel() }
        visiblePreviewTasks.removeAll(keepingCapacity: true)
        let resolver = ClipboardVisualPreviewSourceResolver()
        let ordered = items.compactMap { item -> (item: ClipboardItem, priority: Int)? in
            guard let source = resolver.source(for: item) else { return nil }
            switch source {
            case .embeddedImage:
                return (item, 0)
            case .localFile:
                return (item, 1)
            case .webpage:
                // Network metadata is intentionally visible-only. A slow web
                // endpoint must never hold up local previews while the shelf
                // is being presented or scrolled.
                return nil
            }
        }
        .sorted { lhs, rhs in
            if lhs.item.id == selectedItemID { return true }
            if rhs.item.id == selectedItemID { return false }
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            return lhs.item.sequence > rhs.item.sequence
        }
        let prefetched = Array(ordered.prefix(8).map(\.item))
        previewTask = Task { [weak self] in
            guard let self else { return }
            for item in prefetched {
                guard !Task.isCancelled else { return }
                let interval = DisplayPilotPerformanceTracer.begin(
                    "Clipboard-Thumbnail",
                    budgetMilliseconds: 50
                )
                let image = await self.previewService.preview(for: item)
                DisplayPilotPerformanceTracer.end(interval)
                guard !Task.isCancelled,
                      let cell = self.cells.first(where: { $0.id == item.id })
                else { continue }
                cell.setPreviewImage(image)
            }
        }
    }

    func cardBecameVisible(_ itemID: String) {
        guard visiblePreviewTasks[itemID] == nil,
              cells.first(where: { $0.id == itemID })?.previewImage == nil,
              let item = rawItemsByID[itemID],
              ClipboardVisualPreviewSourceResolver().source(for: item) != nil
        else { return }
        visiblePreviewTasks[itemID] = Task { [weak self] in
            guard let self else { return }
            let interval = DisplayPilotPerformanceTracer.begin(
                "Clipboard-Visible-Thumbnail",
                budgetMilliseconds: 50
            )
            let image = await self.previewService.preview(
                for: item,
                allowsWebContent: self.settings.showsWebPreviews
            )
            DisplayPilotPerformanceTracer.end(interval)
            guard !Task.isCancelled else { return }
            self.cells.first(where: { $0.id == itemID })?.setPreviewImage(image)
            self.visiblePreviewTasks[itemID] = nil
        }
    }

    func cardBecameHidden(_ itemID: String) {
        visiblePreviewTasks[itemID]?.cancel()
        visiblePreviewTasks[itemID] = nil
        Task { await previewService.cancelPreview(for: itemID) }
    }
}
