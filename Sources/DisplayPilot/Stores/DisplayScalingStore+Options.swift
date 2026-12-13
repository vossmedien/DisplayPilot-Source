import Foundation

extension DisplayScalingStore {
    func refresh(displays: [DimmableDisplay], force: Bool = false) {
        guard hasDisplayControlAccess else { return }
        let signature = Self.cacheSignature(for: displays)
        guard force || signature != cachedDisplaySignature || optionsByDisplayID.isEmpty else {
            return
        }

        let startedAt = DisplayPerformanceTimer.now()
        var nextOptionsByDisplayID: [UInt32: [DisplayScaleOption]] = [:]

        for display in displays {
            do {
                nextOptionsByDisplayID[display.id] = try service.options(for: display)
            } catch {
                nextOptionsByDisplayID[display.id] = []
            }
        }

        optionsByDisplayID = nextOptionsByDisplayID
        cachedDisplaySignature = signature

        let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
        DisplayPilotLog.performance.info("Display modes refreshed for \(displays.count, privacy: .public) displays in \(elapsed, privacy: .public) ms")
    }

    func options(for display: DimmableDisplay) -> [DisplayScaleOption] {
        optionsByDisplayID[display.id] ?? []
    }

    func displaySettingsOptions(for display: DimmableDisplay) -> [DisplayScaleOption] {
        DisplayScaleOption.displaySettingsOptions(
            from: options(for: display),
            isBuiltInDisplay: display.isBuiltIn
        )
    }

    func scaleOptions(for display: DimmableDisplay, includesExtendedResolutions: Bool) -> [DisplayScaleOption] {
        if includesExtendedResolutions {
            return options(for: display)
        }

        return displaySettingsOptions(for: display)
    }

    func diagnosticSummary(for display: DimmableDisplay, includesExtendedResolutions: Bool) -> String {
        let visibleOptions = scaleOptions(for: display, includesExtendedResolutions: includesExtendedResolutions)
        let standardOptions = displaySettingsOptions(for: display)
        let extendedOptions = options(for: display)
        let modeTitle = includesExtendedResolutions
            ? L10n.string("scaling.diagnostic.extended", "Erweitert")
            : L10n.string("scaling.diagnostic.standard", "Standard")
        let maximumTitle = visibleOptions.last?.title ?? L10n.string("layout.state.unknown", "Unbekannt")

        return L10n.format(
            "scaling.diagnostic.format",
            "%@: %d Modi · Standard %d · Erweitert %d · Max %@",
            modeTitle,
            visibleOptions.count,
            standardOptions.count,
            extendedOptions.count,
            maximumTitle
        )
    }

    func currentOption(for display: DimmableDisplay) -> DisplayScaleOption? {
        options(for: display).first(where: \.isCurrent)
    }

    func normalizedScalePosition(for display: DimmableDisplay, includesExtendedResolutions: Bool) -> Double? {
        let options = scaleOptions(for: display, includesExtendedResolutions: includesExtendedResolutions)
        guard options.count > 1,
              let currentOption = currentOption(for: display),
              let index = options.firstIndex(where: { $0.id == currentOption.id })
        else {
            return nil
        }

        return Double(index) / Double(options.count - 1)
    }

    func averageNormalizedScalePosition(
        for displays: [DimmableDisplay],
        includesExtendedResolutions: Bool
    ) -> Double {
        let positions = displays.compactMap {
            normalizedScalePosition(for: $0, includesExtendedResolutions: includesExtendedResolutions)
        }
        guard !positions.isEmpty else {
            return 0.5
        }

        return positions.reduce(0, +) / Double(positions.count)
    }
}
