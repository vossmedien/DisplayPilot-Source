import CoreGraphics
import Foundation

private struct WindowSwitcherLiveWindowIdentity: Hashable, Sendable {
    let windowID: CGWindowID
    let processIdentifier: pid_t
}

private enum WindowSwitcherWindowLivenessSnapshot {
    nonisolated static func current() -> Set<WindowSwitcherLiveWindowIdentity>? {
        guard let rawWindows = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        return Set(rawWindows.compactMap { dictionary in
            guard let windowNumber = dictionary[kCGWindowNumber as String] as? NSNumber,
                  let ownerPID = dictionary[kCGWindowOwnerPID as String] as? NSNumber,
                  windowNumber.uint64Value <= UInt64(UInt32.max),
                  ownerPID.int64Value > 0,
                  ownerPID.int64Value <= Int64(Int32.max)
            else { return nil }

            return WindowSwitcherLiveWindowIdentity(
                windowID: CGWindowID(windowNumber.uint32Value),
                processIdentifier: pid_t(ownerPID.int32Value)
            )
        })
    }
}

extension WindowSwitcherStore {
    func startPresentedWindowLivenessMonitoring() {
        stopPresentedWindowLivenessMonitoring()
        windowLivenessTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, let self, self.isPresented else { return }

                let liveWindows = await Task.detached(priority: .utility) {
                    WindowSwitcherWindowLivenessSnapshot.current()
                }.value
                guard !Task.isCancelled,
                      self.isPresented,
                      let liveWindows
                else { continue }

                self.removeClosedWindows(notFoundIn: liveWindows)
            }
        }
    }

    func stopPresentedWindowLivenessMonitoring() {
        windowLivenessTask?.cancel()
        windowLivenessTask = nil
    }

    private func removeClosedWindows(
        notFoundIn liveWindows: Set<WindowSwitcherLiveWindowIdentity>
    ) {
        let removedItems = items.filter { item in
            guard let windowID = item.windowID, item.processIdentifier > 0 else {
                // AX-only and windowless application entries have no CG identity.
                // Their lifecycle is handled by the existing app/AX refresh paths.
                return false
            }
            return !liveWindows.contains(WindowSwitcherLiveWindowIdentity(
                windowID: windowID,
                processIdentifier: item.processIdentifier
            ))
        }
        guard !removedItems.isEmpty else { return }

        let removedIDs = Set(removedItems.map(\.id))
        let previouslySelectedID = selectedItem?.id
        let previousIndex = selectedIndex
        let previousItems = items
        let nextItems = items.filter { !removedIDs.contains($0.id) }

        invalidatePreviewBindings(
            changingFrom: previousItems,
            to: nextItems,
            authoritative: false
        )
        items = nextItems
        warmedItems.removeAll { removedIDs.contains($0.id) }
        // An enrichment started before the close still owns the old fast-index
        // snapshot and could otherwise put the closed window back into the warm
        // cache for the next invocation.
        enrichmentTask?.cancel()
        enrichmentTask = nil
        warmedItemsAreAuthoritative = false
        presentationStability.remove(itemIDs: removedIDs)

        let visibleItems = filteredItems
        if let previouslySelectedID,
           let preservedIndex = visibleItems.firstIndex(where: { $0.id == previouslySelectedID }) {
            selectedIndex = preservedIndex
        } else {
            selectedIndex = min(previousIndex, max(visibleItems.count - 1, 0))
        }

        refreshPresentationState()
        capturePreviews()
        scheduleEnrichment(fastItems: nextItems)
        Self.logger.info(
            "Removed \(removedIDs.count, privacy: .public) closed window(s) from the presented switcher"
        )
    }
}
