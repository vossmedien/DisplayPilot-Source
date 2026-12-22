import AppKit
import CoreGraphics
import Foundation

protocol DisplayControlling: Sendable {
    func snapshot() throws -> DisplaySnapshot
    func apply(_ preset: DisplayPreset) throws
    func apply(_ preset: DisplayPreset, rememberedLayouts: [String: RememberedDisplayLayout]) throws
    func applySingleDisplay(displayID: CGDirectDisplayID) throws
    func applyBuiltInDisplayOnly() throws
    func applyRememberedDisplayLayout(_ layout: RememberedDisplayLayout) throws
    func setDisplayEnabled(_ display: ManagedExternalDisplay, isEnabled: Bool) throws -> DisplaySnapshot
    func setDisplayEnabled(_ displayID: CGDirectDisplayID, isEnabled: Bool) throws -> DisplaySnapshot
    func reactivateDisabledDisplay(_ displayID: CGDirectDisplayID) throws -> DisplaySnapshot
}

extension DisplayControlling {
    func apply(_ preset: DisplayPreset, rememberedLayouts: [String: RememberedDisplayLayout]) throws {
        try apply(preset)
    }

    func applyRememberedDisplayLayout(_ layout: RememberedDisplayLayout) throws {}

    func reactivateDisabledDisplay(_ displayID: CGDirectDisplayID) throws -> DisplaySnapshot {
        try setDisplayEnabled(displayID, isEnabled: true)
    }
}

@_silgen_name("CGSConfigureDisplayEnabled")
private func CGSConfigureDisplayEnabled(
    _ config: CGDisplayConfigRef,
    _ display: CGDirectDisplayID,
    _ enabled: Bool
) -> CGError

enum NativeDisplayError: LocalizedError {
    case noOnlineDisplays
    case missingDisplay(CGDirectDisplayID)
    case configurationFailed(CGError)
    case configurationDidNotConverge(expected: [CGDirectDisplayID], actual: [CGDirectDisplayID])
    case modeNotFound(CGDirectDisplayID, Int, Int)

    var errorDescription: String? {
        switch self {
        case .noOnlineDisplays:
            L10n.string("display.error.noDisplays", "Keine Displays gefunden.")
        case .missingDisplay(let displayID):
            L10n.format("display.error.missing", "Display %u ist nicht verbunden.", displayID)
        case .configurationFailed(let error):
            L10n.format("display.error.configurationFailed", "Display-Konfiguration fehlgeschlagen: %d.", error.rawValue)
        case .configurationDidNotConverge(let expected, let actual):
            L10n.format(
                "display.error.configurationDidNotConverge",
                "Die Display-Konfiguration wurde von macOS nicht vollst\u{00E4}ndig \u{00FC}bernommen. Erwartet: %@, aktiv: %@.",
                expected.map(String.init).joined(separator: ", "),
                actual.map(String.init).joined(separator: ", ")
            )
        case .modeNotFound(let displayID, let width, let height):
            L10n.format(
                "display.error.modeNotFound",
                "Keine passende Auflösung %dx%d für Display %u gefunden.",
                width,
                height,
                displayID
            )
        }
    }
}

struct NativeDisplayClient: DisplayControlling {
    struct DisplayTarget: Sendable {
        let id: CGDirectDisplayID
        let width: Int?
        let height: Int?
        let refreshRate: Double?
        let origin: CGPoint
    }

    func snapshot() throws -> DisplaySnapshot {
        let onlineDisplays = try onlineDisplayIDs()
        let activeDisplays = try activeDisplayIDs()
        let connections = displayConnections(onlineDisplays: onlineDisplays, activeDisplays: activeDisplays)
        let state = state(from: connections)

        return DisplaySnapshot(
            state: state,
            currentCommand: state.title,
            capturedAt: Date(),
            displays: connections,
            disabledDisplays: disabledDisplays(onlineDisplays: onlineDisplays)
        )
    }

    func apply(_ preset: DisplayPreset) throws {
        try apply(preset, rememberedLayouts: [:])
    }

    func apply(_ preset: DisplayPreset, rememberedLayouts: [String: RememberedDisplayLayout]) throws {
        switch preset.kind {
        case .workspace(let scope):
            try applyWorkspace(scope, rememberedLayouts: rememberedLayouts)
        case .displaySet(let selection):
            try applyDisplaySelection(selection)
        }
    }

    func applySingleDisplay(displayID: CGDirectDisplayID) throws {
        try applySingleWorkspaceDisplay(displayID)
        settleAfterDisplayConfiguration()
    }

    func applyBuiltInDisplayOnly() throws {
        try applySingleWorkspaceDisplay(try builtInDisplayIDIncludingSwitchedOff())
        settleAfterDisplayConfiguration()
    }

    func setDisplayEnabled(_ display: ManagedExternalDisplay, isEnabled: Bool) throws -> DisplaySnapshot {
        if let target = externalDisplayTargets()[display] {
            return try setDisplayEnabled(target.id, isEnabled: isEnabled)
        }
        // A switched-off display is offline, so only its hardware identity finds it again.
        guard isEnabled,
              let disabled = disabledDisplays(onlineDisplays: (try? onlineDisplayIDs()) ?? [])
                .first(where: { $0.knownIdentity == display.identity })
        else {
            throw NativeDisplayError.missingDisplay(0)
        }
        return try reactivateDisabledDisplay(disabled.displayID)
    }

    func setDisplayEnabled(_ displayID: CGDirectDisplayID, isEnabled: Bool) throws -> DisplaySnapshot {
        var config: CGDisplayConfigRef?
        var error = CGBeginDisplayConfiguration(&config)
        guard error == .success, let config else {
            throw NativeDisplayError.configurationFailed(error)
        }

        do {
            try configureDisplayEnabled(displayID, isEnabled: isEnabled, in: config)
            error = CGCompleteDisplayConfiguration(config, .permanently)
            guard error == .success else {
                throw NativeDisplayError.configurationFailed(error)
            }
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }

        return try snapshot()
    }

    func configureDisplayEnabled(
        _ displayID: CGDirectDisplayID,
        isEnabled: Bool,
        in config: CGDisplayConfigRef
    ) throws {
        if isEnabled { SwitchedOffDisplayLedger.record(displayID, isEnabled: true) }
        guard DisplayEnabledStateWrite.isRequired(
            isEnabled: isEnabled,
            isOnline: CGDisplayIsOnline(displayID) != 0
        ) else {
            return
        }
        let error = CGSConfigureDisplayEnabled(config, displayID, isEnabled)
        guard error == .success else {
            throw NativeDisplayError.configurationFailed(error)
        }
        if !isEnabled { SwitchedOffDisplayLedger.record(displayID, isEnabled: false) }
    }
}
