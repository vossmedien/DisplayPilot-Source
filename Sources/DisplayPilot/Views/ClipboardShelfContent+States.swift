import SwiftUI

enum ClipboardShelfCoordinateSpace {
    static let viewport = "displaypilot.clipboard-shelf.viewport"
}

extension ClipboardShelfContent {
    var disabledState: some View {
        VStack(spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 24))
                .foregroundStyle(.secondary)
            Text(L10n.string("clipboard.shelf.disabled.title", "Zwischenablageverlauf ist ausgeschaltet"))
                .font(.headline)
            Button(L10n.string("clipboard.shelf.openSettings", "Datenschutz-Einstellungen öffnen")) {
                store.openSettings()
            }
        }
    }

    var emptyState: some View {
        ContentUnavailableView(
            L10n.format(
                "clipboard.shelf.empty.scopeTitle",
                "Keine Einträge in %@",
                store.selectedScopeOption.title
            ),
            systemImage: store.selectedScopeOption.systemImage,
            description: Text(L10n.string(
                "clipboard.shelf.empty.scopeDetail",
                "Wechsle den Bereich oder passe die zugehörigen Regeln in der Bibliothek an."
            ))
        )
    }

    var failedState: some View {
        ContentUnavailableView {
            Label(L10n.string("clipboard.shelf.failed.title", "Verlauf nicht verfügbar"), systemImage: "exclamationmark.triangle")
        } actions: {
            Button(L10n.string("common.retry", "Erneut versuchen")) {
                store.load(query: store.searchText, isWarmUp: false)
            }
        }
    }
}

/// Mutable reference storage intentionally avoids publishing on every native scroll
/// callback. Sampling must observe the UI, not invalidate it and perturb the result.
final class ClipboardShelfScrollMetricsSession {
    private(set) var isActive = false
    private var lastTimestamp: TimeInterval?
    private var samples: [Double] = []

    func begin(at timestamp: TimeInterval) {
        isActive = true
        samples.removeAll(keepingCapacity: true)
        lastTimestamp = timestamp
    }

    func record(at timestamp: TimeInterval) -> Double? {
        guard isActive, let previous = lastTimestamp else { return nil }
        lastTimestamp = timestamp
        let milliseconds = (timestamp - previous) * 1_000
        guard milliseconds > 0 else { return nil }
        if samples.count == 600 { samples.removeFirst(100) }
        samples.append(milliseconds)
        return milliseconds
    }

    func finish() -> [Double] {
        isActive = false
        lastTimestamp = nil
        defer { samples.removeAll(keepingCapacity: true) }
        return samples
    }
}

/// Rapid keyboard navigation should not stack several scroll animations on top
/// of each other. Native trackpad scrolling remains untouched.
final class ClipboardShelfRevealCadence {
    private var lastRevealAt: TimeInterval?

    func shouldAnimate(at timestamp: TimeInterval) -> Bool {
        defer { lastRevealAt = timestamp }
        guard let lastRevealAt else { return true }
        return timestamp - lastRevealAt >= 0.18
    }
}
