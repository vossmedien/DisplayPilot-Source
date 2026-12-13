import CoreGraphics
import Foundation

enum DisplayScalingError: LocalizedError {
    case noModes(String)
    case modeMissing(String)
    case configurationFailed(CGError)

    var errorDescription: String? {
        switch self {
        case .noModes(let displayName):
            L10n.format("scaling.error.noModes", "Keine skalierbaren Modi für %@ gefunden.", displayName)
        case .modeMissing(let displayName):
            L10n.format("scaling.error.modeMissing", "Der gewählte Skalierungsmodus für %@ ist nicht mehr verfügbar.", displayName)
        case .configurationFailed(let error):
            L10n.format("scaling.error.configurationFailed", "Skalierung konnte nicht angewendet werden: %d.", error.rawValue)
        }
    }
}

struct DisplayScalingService: DisplayScalingControlling {
    func options(for display: DimmableDisplay) throws -> [DisplayScaleOption] {
        let displayID = CGDirectDisplayID(display.id)
        guard let modes = CGDisplayCopyAllDisplayModes(displayID, scalingModeOptions()) as? [CGDisplayMode],
              let currentMode = CGDisplayCopyDisplayMode(displayID)
        else {
            throw DisplayScalingError.noModes(display.name)
        }

        let desktopModes = modes.filter {
            $0.isUsableForDesktopGUI() && $0.width > 0 && $0.height > 0
        }
        let referenceMode = desktopModes.max {
            ($0.pixelWidth * $0.pixelHeight) < ($1.pixelWidth * $1.pixelHeight)
        }
        let referenceAspectRatio = referenceMode.map {
            aspectRatio(width: $0.pixelWidth, height: $0.pixelHeight)
        } ?? aspectRatio(width: currentMode.pixelWidth, height: currentMode.pixelHeight)

        let options = desktopModes
            .filter { mode in
                isCurrentMode(mode, currentMode: currentMode) ||
                    abs(aspectRatio(width: mode.width, height: mode.height) - referenceAspectRatio) < 0.08
            }
            .map { mode in
                makeOption(from: mode, currentMode: currentMode)
            }

        let uniqueOptions = Dictionary(grouping: options, by: \.id)
            .compactMap { _, options in
                options.sorted { lhs, rhs in
                    if lhs.isCurrent != rhs.isCurrent {
                        return lhs.isCurrent
                    }

                    if lhs.refreshRate != rhs.refreshRate {
                        return lhs.refreshRate > rhs.refreshRate
                    }

                    return lhs.pixelWidth * lhs.pixelHeight > rhs.pixelWidth * rhs.pixelHeight
                }
                .first
            }
            .sorted { lhs, rhs in
                if lhs.width * lhs.height != rhs.width * rhs.height {
                    return lhs.width * lhs.height < rhs.width * rhs.height
                }

                return lhs.refreshRate < rhs.refreshRate
            }

        guard !uniqueOptions.isEmpty else {
            throw DisplayScalingError.noModes(display.name)
        }

        return uniqueOptions
    }

    func apply(_ option: DisplayScaleOption, to display: DimmableDisplay) throws {
        let displayID = CGDirectDisplayID(display.id)
        guard let mode = mode(matching: option, for: displayID) else {
            throw DisplayScalingError.modeMissing(display.name)
        }

        var config: CGDisplayConfigRef?
        var error = CGBeginDisplayConfiguration(&config)
        guard error == .success, let config else {
            throw DisplayScalingError.configurationFailed(error)
        }

        error = CGConfigureDisplayWithDisplayMode(config, displayID, mode, nil)
        guard error == .success else {
            CGCancelDisplayConfiguration(config)
            throw DisplayScalingError.configurationFailed(error)
        }

        error = CGCompleteDisplayConfiguration(config, .permanently)
        guard error == .success else {
            throw DisplayScalingError.configurationFailed(error)
        }
    }

    private func mode(matching option: DisplayScaleOption, for displayID: CGDirectDisplayID) -> CGDisplayMode? {
        guard let modes = CGDisplayCopyAllDisplayModes(displayID, scalingModeOptions()) as? [CGDisplayMode] else {
            return nil
        }

        return modes.first { mode in
            mode.ioDisplayModeID == option.modeID
        } ?? modes.first { mode in
            mode.width == option.width &&
                mode.height == option.height &&
                mode.pixelWidth == option.pixelWidth &&
                mode.pixelHeight == option.pixelHeight
        }
    }

    private func makeOption(from mode: CGDisplayMode, currentMode: CGDisplayMode) -> DisplayScaleOption {
        DisplayScaleOption(
            id: "\(mode.width)x\(mode.height)-\(mode.pixelWidth)x\(mode.pixelHeight)",
            modeID: mode.ioDisplayModeID,
            width: mode.width,
            height: mode.height,
            pixelWidth: mode.pixelWidth,
            pixelHeight: mode.pixelHeight,
            refreshRate: mode.refreshRate,
            isCurrent: isCurrentMode(mode, currentMode: currentMode)
        )
    }

    private func isCurrentMode(_ mode: CGDisplayMode, currentMode: CGDisplayMode) -> Bool {
        mode.ioDisplayModeID == currentMode.ioDisplayModeID ||
            (
                mode.width == currentMode.width &&
                mode.height == currentMode.height &&
                mode.pixelWidth == currentMode.pixelWidth &&
                mode.pixelHeight == currentMode.pixelHeight
            )
    }

    private func aspectRatio(width: Int, height: Int) -> Double {
        guard height > 0 else {
            return 0
        }

        return Double(width) / Double(height)
    }

    private func scalingModeOptions() -> CFDictionary {
        [
            kCGDisplayShowDuplicateLowResolutionModes as String: true
        ] as CFDictionary
    }
}
