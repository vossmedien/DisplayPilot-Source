import Foundation

@MainActor
extension DisplayStore {
    func handleDisplayLayoutMemory(
        snapshot: DisplaySnapshot,
        capturesDisplayLayout: Bool,
        restoresRememberedLayout: Bool
    ) -> RememberedDisplayLayout? {
        guard !snapshot.displays.isEmpty else {
            lastDisplayLayoutTopologyKey = nil
            pendingRememberedLayoutTopologyKey = nil
            return nil
        }

        let observedTopologyKey = RememberedDisplayLayout.topologyKey(for: snapshot.displays)
        let previousTopologyKey = lastDisplayLayoutTopologyKey
        let isInitialObservation = previousTopologyKey == nil
        let topologyChanged = previousTopologyKey != observedTopologyKey
        lastDisplayLayoutTopologyKey = observedTopologyKey

        if isInitialObservation {
            // Launch and restart are observation-only. Never mutate the user's
            // current display arrangement merely because DisplayPilot started.
            pendingRememberedLayoutTopologyKey = nil
        } else if topologyChanged {
            pendingRememberedLayoutTopologyKey = restoresRememberedLayout
                ? observedTopologyKey
                : nil
        }

        guard let currentLayout = RememberedDisplayLayout(snapshot: snapshot) else {
            return nil
        }

        if restoresRememberedLayout,
           pendingRememberedLayoutTopologyKey == observedTopologyKey,
           let rememberedLayout = RememberedDisplayLayout.bestMatch(
               for: snapshot.displays,
               in: settingsStore.settings.displayLayoutsByTopology
           ),
           !rememberedLayout.hasSameGeometry(as: snapshot) {
            pendingRememberedLayoutTopologyKey = nil
            return rememberedLayout
        }

        if pendingRememberedLayoutTopologyKey == observedTopologyKey {
            pendingRememberedLayoutTopologyKey = nil
        }

        if capturesDisplayLayout {
            rememberDisplayLayoutIfNeeded(currentLayout)
        }

        return nil
    }

    func applyRememberedDisplayLayout(_ layout: RememberedDisplayLayout) {
        DisplayPilotLog.display.info("Remembered display layout restore requested")
        runDisplayTask(capturesDisplayLayout: false, requiresDisplayControlAccess: true) { controller in
            try controller.applyRememberedDisplayLayout(layout)
            return try controller.snapshot()
        }
    }

    private func rememberDisplayLayoutIfNeeded(_ layout: RememberedDisplayLayout) {
        // `capturedAt` changes on every capture; only a new arrangement is worth persisting.
        guard settingsStore.settings.displayLayoutsByTopology[layout.topologyKey]?.displays != layout.displays else {
            return
        }

        settingsStore.rememberDisplayLayout(layout)
        DisplayPilotLog.display.info("Remembered display layout captured")
    }
}
