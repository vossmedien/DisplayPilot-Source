import Foundation

@MainActor
extension AdaptiveDisplayStore {
    func contextBrightness(
        builtIn: DimmableDisplay,
        requestedReason: AdaptiveDisplayReason
    ) async -> (value: Double, reason: AdaptiveDisplayReason, source: String)? {
        if let bundleIdentifier = frontmostBundleIdentifier,
           let value = settings.brightnessByBundleIdentifier[bundleIdentifier] {
            return (value, .applicationProfile, bundleIdentifier)
        }
        if let workspaceID = activeWorkspaceID,
           let value = settings.brightnessByWorkspaceID[workspaceID] {
            return (value, .workspaceProfile, workspaceID)
        }
        if settings.usesSchedules,
           let schedule = AdaptiveDisplayEngine.scheduleTarget(at: Date(), schedules: settings.schedules) {
            return (schedule.targetBrightness, .schedule, schedule.name.isEmpty ? schedule.id : schedule.name)
        }
        if settings.usesSchedules, settings.usesSolarAnchors {
            let target = AdaptiveDisplayEngine.solarTarget(at: Date(), settings: settings)
            return (target, .schedule, L10n.string("adaptive.solar.source", "Lokaler Sonnenzeitplan"))
        }
        if settings.usesAmbientLight {
            let availability = await ambientProvider.currentReading()
            ambientAvailability = availability
            if case .available(let reading) = availability {
                return (
                    AdaptiveDisplayEngine.ambientBrightness(lux: reading.lux),
                    .ambientLight,
                    "\(reading.source) · \(Int(reading.lux.rounded())) lx"
                )
            }
        }
        guard allowsBuiltInBrightnessSync else { return nil }
        let sourceValue = dimmingStore.brightness(for: builtIn.id)
        return (sourceValue, requestedReason, builtIn.name)
    }

    func learnManualCorrection(_ selected: Double, for display: DimmableDisplay) {
        let key = DisplayHardwareStore.displayKey(for: display)
        let calibration = settings.calibrationsByDisplayKey[key] ?? AdaptiveDisplayCalibration(displayKey: key)
        let expected = decisions.first(where: { $0.displayKey == key })?.targetBrightness
            ?? dimmingStore.brightness(for: display.id)
        updateSettings { value in
            var next = calibration
            next.learnedCorrection = AdaptiveDisplayEngine.learnedCorrection(
                expected: expected,
                manuallySelected: selected,
                currentCorrection: calibration.learnedCorrection
            )
            value.calibrationsByDisplayKey[key] = next
        }
        lastMessage = L10n.format("adaptive.learned", "Korrektur für %@ lokal gelernt.", display.name)
    }

    func decisionSummary(_ values: [AdaptiveDisplayDecision]) -> String {
        guard let first = values.first else {
            return L10n.string("adaptive.noChanges", "Keine adaptive Änderung erforderlich.")
        }
        return L10n.format(
            "adaptive.applied",
            "%@ folgt %@ mit %d%%.",
            first.displayName,
            first.sourceDescription,
            Int((first.targetBrightness * 100).rounded())
        )
    }

    func setTemporaryOverride(minutes: Int?) {
        updateSettings { value in
            value.manualOverrideUntil = minutes.map { Date().addingTimeInterval(Double(max($0, 1)) * 60) }
        }
        lastMessage = minutes == nil
            ? L10n.string("adaptive.override.ended", "Manuelles Überschreiben beendet.")
            : L10n.format("adaptive.override.started", "Automatik für %d Minuten ausgesetzt.", minutes ?? 0)
    }

    /// Manual external changes feed the learned per-monitor offset for later syncs.
    func learnManualCorrectionIfEnabled(_ brightness: Double, for display: DimmableDisplay) {
        guard !display.isBuiltIn, settings.isEnabled else { return }
        learnManualCorrection(min(max(brightness, 0), 1), for: display)
    }

    /// The periodic check only follows a changed source; re-applying an unchanged
    /// one would undo every manual monitor adjustment within 30 seconds.
    func isUnchangedPeriodicContext(
        _ context: (value: Double, reason: AdaptiveDisplayReason, source: String),
        requestedReason: AdaptiveDisplayReason
    ) -> Bool {
        guard requestedReason == .schedule, let lastAppliedContext,
              lastAppliedContext.source == context.source
        else { return false }
        return !AdaptiveDisplayEngine.shouldApply(
            current: lastAppliedContext.value, target: context.value, hysteresis: settings.hysteresis
        )
    }

    /// Cursor-focused brightness keys mean each display is adjusted on its own;
    /// mirroring built-in Mac brightness onto external monitors would undo that.
    var allowsBuiltInBrightnessSync: Bool {
        settings.syncsExternalDisplays && !dimmingStore.followsFocusedDisplayForBrightnessKeys
    }

    func handleSystemBrightnessChanged() {
        guard settings.isEnabled, !settings.isPaused, allowsBuiltInBrightnessSync else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            self?.applyNow(reason: .synchronizedBrightness)
        }
    }

    /// Screen-parameter signals also fire for external brightness changes, so they
    /// may only follow a changed source and never undo a manual monitor value.
    func followSourceIfChanged() {
        guard settings.isEnabled, !settings.isPaused, allowsBuiltInBrightnessSync else { return }
        applyNow(reason: .schedule)
    }
}

extension AdaptiveDisplaySettings {
    /// Settings without learned offsets: their change must not reset the periodic cache.
    var ignoringLearnedCorrections: AdaptiveDisplaySettings {
        var copy = self
        for key in copy.calibrationsByDisplayKey.keys { copy.calibrationsByDisplayKey[key]?.learnedCorrection = 0 }
        return copy
    }
}
