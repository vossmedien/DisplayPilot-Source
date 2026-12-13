import Foundation

extension DisplayScalingStore {
    func apply(_ option: DisplayScaleOption, to display: DimmableDisplay, refreshDisplays: @escaping () -> Void) {
        guard hasDisplayControlAccess, !isWorking else {
            return
        }

        operationGeneration &+= 1
        let generation = operationGeneration
        isWorking = true
        lastError = nil
        lastMessage = nil

        Task { @MainActor in
            defer {
                if operationGeneration == generation {
                    isWorking = false
                }
            }
            guard operationGeneration == generation, hasDisplayControlAccess else { return }
            do {
                try service.apply(option, to: display)
                lastMessage = L10n.format("scaling.applied.one", "%@ auf %@ gesetzt.", display.name, option.title)
                DiagnosticsEventStore.shared.recordInfo(source: "DisplayScaling", message: lastMessage)
                invalidateCache()
                refreshDisplays()
            } catch {
                lastError = error.localizedDescription
                DiagnosticsEventStore.shared.recordError(source: "DisplayScaling", message: lastError)
            }
        }
    }

    func applyNormalizedScale(
        _ normalizedScale: Double,
        to displays: [DimmableDisplay],
        includesExtendedResolutions: Bool,
        refreshDisplays: @escaping () -> Void
    ) {
        guard hasDisplayControlAccess, !isWorking else {
            return
        }

        operationGeneration &+= 1
        let generation = operationGeneration
        isWorking = true
        lastError = nil
        lastMessage = nil

        Task { @MainActor in
            defer {
                if operationGeneration == generation {
                    isWorking = false
                }
            }
            guard operationGeneration == generation, hasDisplayControlAccess else { return }
            var appliedCount = 0
            do {
                for display in displays {
                    guard operationGeneration == generation, hasDisplayControlAccess else { return }
                    guard let option = option(
                        for: display,
                        normalizedScale: normalizedScale,
                        includesExtendedResolutions: includesExtendedResolutions
                    ) else {
                        continue
                    }

                    try service.apply(option, to: display)
                    appliedCount += 1
                }

                lastMessage = L10n.format("scaling.applied.many", "Skalierung auf %d Displays angewendet.", appliedCount)
                DiagnosticsEventStore.shared.recordInfo(source: "DisplayScaling", message: lastMessage)
                invalidateCache()
                refreshDisplays()
            } catch {
                lastError = error.localizedDescription
                DiagnosticsEventStore.shared.recordError(source: "DisplayScaling", message: lastError)
            }
        }
    }

    func applyStoredOptions(
        _ optionIDByDisplayID: [String: String],
        to displays: [DimmableDisplay],
        refreshDisplays: @escaping () -> Void
    ) {
        guard hasDisplayControlAccess, !optionIDByDisplayID.isEmpty, !isWorking else {
            return
        }

        operationGeneration &+= 1
        let generation = operationGeneration
        isWorking = true
        lastError = nil
        lastMessage = nil

        Task { @MainActor in
            defer {
                if operationGeneration == generation {
                    isWorking = false
                }
            }
            guard operationGeneration == generation, hasDisplayControlAccess else { return }
            var appliedCount = 0
            do {
                for display in displays {
                    guard operationGeneration == generation, hasDisplayControlAccess else { return }
                    let keys = Self.profileKeys(for: display)
                    guard let optionID = keys.compactMap({ optionIDByDisplayID[$0] }).first,
                          let option = options(for: display).first(where: { $0.id == optionID })
                    else {
                        continue
                    }

                    try service.apply(option, to: display)
                    appliedCount += 1
                }

                if appliedCount > 0 {
                    lastMessage = L10n.format("scaling.applied.many", "Skalierung auf %d Displays angewendet.", appliedCount)
                    DiagnosticsEventStore.shared.recordInfo(source: "DisplayScaling", message: lastMessage)
                    invalidateCache()
                    refreshDisplays()
                }
            } catch {
                lastError = error.localizedDescription
                DiagnosticsEventStore.shared.recordError(source: "DisplayScaling", message: lastError)
            }
        }
    }

    private func option(
        for display: DimmableDisplay,
        normalizedScale: Double,
        includesExtendedResolutions: Bool
    ) -> DisplayScaleOption? {
        let options = scaleOptions(for: display, includesExtendedResolutions: includesExtendedResolutions)
        guard !options.isEmpty else {
            return nil
        }

        let clampedScale = min(max(normalizedScale, 0), 1)
        let index = Int((clampedScale * Double(options.count - 1)).rounded())
        return options[min(max(index, 0), options.count - 1)]
    }
}
