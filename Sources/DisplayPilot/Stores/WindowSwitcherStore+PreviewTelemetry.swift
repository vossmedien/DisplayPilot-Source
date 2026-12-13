import Foundation

extension WindowSwitcherStore {
    func beginPreviewVisibilityMeasurement() {
        previewPresentationStartedAt = .now
        didRecordVisiblePreviewLatency = false
    }

    func recordCachedPreviewVisibleIfNeeded() {
        guard presentationStore.state.items.contains(where: {
            $0.previewCell.preview != nil
        }) else { return }
        recordPreviewVisibleIfNeeded(path: .cached)
    }

    func recordColdPreviewVisibleIfNeeded() {
        recordPreviewVisibleIfNeeded(path: .cold)
    }

    private func recordPreviewVisibleIfNeeded(
        path: WindowSwitcherPreviewVisibilityPath
    ) {
        guard isPresented,
              !didRecordVisiblePreviewLatency,
              let startedAt = previewPresentationStartedAt
        else { return }
        didRecordVisiblePreviewLatency = true
        let elapsed = startedAt.duration(to: .now).components
        let milliseconds = max(
            Double(elapsed.seconds) * 1_000 +
                Double(elapsed.attoseconds) / 1_000_000_000_000_000,
            0
        )
        previewCache.recordVisibleLatency(
            UInt64(milliseconds.rounded()),
            path: path
        )
    }
}
