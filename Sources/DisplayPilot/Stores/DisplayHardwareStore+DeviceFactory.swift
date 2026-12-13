import AppKit
import Foundation

@MainActor
extension DisplayHardwareStore {
    func makeDevice(
        from display: DimmableDisplay,
        scalingStore: DisplayScalingStore,
        inputSwitchStore: InputSwitchStore
    ) -> DisplayHardwareDevice {
        let options = scalingStore.options(for: display)
        let currentOption = scalingStore.currentOption(for: display)
        let refreshRates = Array(Set(options.map(\.refreshRate).filter { $0 > 0 })).sorted()
        let ddcStates = ddcControls(for: display)
        let supportedDDCControlCount = ddcStates.filter(\.isWritable).count
        let hasProbedDDCControls = !ddcStates.isEmpty
        let hasReadableDDCControls = ddcStates.contains {
            $0.capability == .readable || $0.capability == .flaky
        }
        let hasTemporarilyUnavailableDDCControls = ddcStates.contains {
            $0.capability == .quarantined || $0.capability == .temporarilyUnavailable
        }
        let ddcCapabilityState: DisplayCapabilityState = if display.isBuiltIn {
            .unsupported
        } else if supportedDDCControlCount > 0 {
            .supported
        } else if hasReadableDDCControls {
            .experimental
        } else if hasTemporarilyUnavailableDDCControls {
            .unavailable
        } else if hasProbedDDCControls {
            .unsupported
        } else {
            .unknown
        }
        let isLG = DisplayIdentity.knownIdentity(for: display) == .lg
        let hdrStatus = hdrStatus(for: display)
        let hasNativeBrightness = Self.supportsNativeBrightness(for: display)
        let hasDDCBrightness = controlState(.brightness, for: display)?.state == .supported
        let hasConfiguredLG = isLG && !inputSwitchStore.lgHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let ddcDetail = display.isBuiltIn
            ? L10n.string("hardware.ddc.unsupportedBuiltIn", "Das interne Display bietet keine DDC/CI-Steuerung.")
            : ddcCapabilityDetail(
                state: ddcCapabilityState,
                supportedControlCount: supportedDDCControlCount
            )
        let brightnessBackend: DisplayCapabilityBackend = hasDDCBrightness ? .ddcCI : (hasNativeBrightness ? .macOS : .softwareDimming)
        let brightnessDetail = hasDDCBrightness
            ? L10n.string("hardware.brightness.hardware", "Hardware-Helligkeit per DDC/CI verfügbar.")
            : (hasNativeBrightness
                ? L10n.string("hardware.nativeBrightness.available", "Display-Helligkeit per macOS verfügbar.")
                : L10n.string("hardware.brightness.software", "Software-Abdunklung bis Schwarz verfügbar."))

        let capabilities: [DisplayHardwareCapability] = [
            DisplayHardwareCapability(
                kind: .scaling,
                state: options.isEmpty ? .unavailable : .supported,
                backend: .coreGraphics,
                detail: options.isEmpty
                    ? L10n.string("scaling.noModes", "Keine skalierbaren Modi für die aktuell sichtbaren Displays gefunden.")
                    : L10n.format("hardware.capability.scaling.detail", "%d Modi", options.count)
            ),
            DisplayHardwareCapability(
                kind: .refreshRate,
                state: refreshRates.isEmpty ? .unknown : .supported,
                backend: .coreGraphics,
                detail: refreshRateSummary(refreshRates)
            ),
            DisplayHardwareCapability(
                kind: .hdr,
                state: hdrStatus.capabilityState,
                backend: .macOS,
                detail: hdrStatus.detail
            ),
            DisplayHardwareCapability(
                kind: .ddc,
                state: ddcCapabilityState,
                backend: display.isBuiltIn ? .unsupported : .ddcCI,
                detail: ddcDetail
            ),
            DisplayHardwareCapability(
                kind: .webOS,
                state: isLG ? .supported : .unsupported,
                backend: isLG ? .webOS : .unsupported,
                detail: hasConfiguredLG
                    ? L10n.string("hardware.webOS.configured", "LG Host konfiguriert.")
                    : L10n.string("hardware.webOS.notConfigured", "Nur für konfigurierte LG webOS-TVs.")
            ),
            DisplayHardwareCapability(
                kind: .brightness,
                state: .supported,
                backend: brightnessBackend,
                detail: brightnessDetail
            ),
            DisplayHardwareCapability(
                kind: .contrast,
                state: controlState(.contrast, for: display)?.state ?? (display.isBuiltIn ? .unsupported : .unknown),
                backend: .ddcCI,
                detail: controlState(.contrast, for: display)?.message ?? ddcDetail
            ),
            DisplayHardwareCapability(
                kind: .volume,
                state: volumeCapabilityState(
                    display: display,
                    hasConfiguredLG: hasConfiguredLG,
                    audioVolumeState: controlState(.audioVolume, for: display)?.state
                ),
                backend: display.isBuiltIn ? .macOS : (hasConfiguredLG ? .webOS : .ddcCI),
                detail: volumeCapabilityDetail(
                    display: display,
                    hasConfiguredLG: hasConfiguredLG,
                    ddcDetail: ddcDetail
                )
            ),
            DisplayHardwareCapability(
                kind: .inputSwitching,
                state: inputSwitchingState(
                    display: display,
                    isLG: isLG,
                    inputSourceState: controlState(.inputSource, for: display)?.state
                ),
                backend: isLG ? .webOS : .ddcCI,
                detail: isLG
                    ? "webOS"
                    : controlState(.inputSource, for: display)?.message ?? ddcDetail
            ),
            DisplayHardwareCapability(
                kind: .power,
                state: display.isBuiltIn
                    ? .unsupported
                    : (isLG ? .experimental : controlState(.powerMode, for: display)?.state ?? .unknown),
                backend: isLG ? .webOS : .ddcCI,
                detail: L10n.string(
                    "hardware.power.experimental",
                    "Physisches Ein/Aus bleibt experimentell und monitorabhängig."
                )
            )
        ]

        return DisplayHardwareDevice(
            id: Self.displayKey(for: display),
            displayID: display.id,
            name: display.name,
            subtitle: display.subtitle,
            isBuiltIn: display.isBuiltIn,
            currentModeTitle: currentOption.map { "\($0.title) · \($0.detail)" } ?? L10n.string("scaling.current.unknown", "Aktuelle Skalierung unbekannt"),
            refreshRateTitle: currentOption.flatMap { option in
                option.refreshRate > 0 ? "\(Int(option.refreshRate.rounded())) Hz" : nil
            } ?? refreshRateSummary(refreshRates),
            scaleKindTitle: scaleKindTitle(for: currentOption),
            hdrStatusTitle: hdrStatus.title,
            hdrMode: hdrStatus.mode,
            capabilities: capabilities
        )
    }

    func ddcCapabilityDetail(
        state: DisplayCapabilityState,
        supportedControlCount: Int
    ) -> String {
        switch state {
        case .supported:
            return L10n.format(
                "hardware.ddc.availableControls",
                "%d DDC/CI-Controls für diesen Monitor verfügbar.",
                supportedControlCount
            )
        case .unsupported:
            return L10n.string(
                "hardware.ddc.noneForDisplay",
                "DDC/CI wurde geprüft, aber dieser Monitor meldet keine stabil nutzbaren Controls."
            )
        case .unknown:
            return L10n.string(
                "hardware.ddc.notProbed",
                "Noch nicht geprüft. Hardware prüfen erkennt, ob dieser Monitor DDC/CI-Regler für Helligkeit, Input oder Power anbietet."
            )
        case .experimental, .unavailable:
            return state.title
        }
    }

    func inputSwitchingState(
        display: DimmableDisplay,
        isLG: Bool,
        inputSourceState: DisplayCapabilityState?
    ) -> DisplayCapabilityState {
        if isLG {
            return .supported
        }

        if display.isBuiltIn {
            return .unsupported
        }

        return inputSourceState ?? .unknown
    }

    func volumeCapabilityState(
        display: DimmableDisplay,
        hasConfiguredLG: Bool,
        audioVolumeState: DisplayCapabilityState?
    ) -> DisplayCapabilityState {
        if display.isBuiltIn || hasConfiguredLG {
            return .supported
        }

        return audioVolumeState ?? .unknown
    }

    func volumeCapabilityDetail(
        display: DimmableDisplay,
        hasConfiguredLG: Bool,
        ddcDetail: String
    ) -> String {
        if display.isBuiltIn {
            return L10n.string(
                "hardware.volume.system.detail",
                "Mac-Systemlautstärke über das aktuelle Standard-Ausgabegerät."
            )
        }

        if hasConfiguredLG {
            return L10n.string("hardware.volume.webOS.detail", "LG-TV-Lautstärke per webOS verfügbar.")
        }

        return controlState(.audioVolume, for: display)?.message ?? ddcDetail
    }
}
