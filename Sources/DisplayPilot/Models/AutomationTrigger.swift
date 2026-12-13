import Foundation

enum AutomationTrigger: Codable, Equatable, Sendable {
    case hotKey(HotKeyAction)
    case shortcut(AppHotKey)
    case displaySetChanged
    case wakeOrUnlock
    case dockingChanged(state: AutomationDockingState)
    case networkSSID(String)
    case powerSource(AutomationPowerSource)
    case batteryLevel(thresholdPercent: Double, direction: AutomationThresholdDirection, hysteresisPercent: Double)
    case thermalState(atLeast: SystemThermalSeverity)
    case memoryPressure(atLeast: SystemMemoryPressureLevel)
    case freeStorageBelow(gigabytes: Double, hysteresisGigabytes: Double)
    case networkAvailability(isAvailable: Bool)
    case schedule(AutomationSchedule)
    case appFocused(bundleIdentifier: String)
    case windowFocused(bundleIdentifier: String?)
    case cursorDisplayChanged
    case workspaceProfileChanged(profileID: String)
    case windowSwitcherSelection(bundleIdentifier: String?)
    case clipboardCaptured(kind: ClipboardItemKind?, sourceBundleIdentifier: String?)
}

enum AutomationEvent: Equatable, Sendable {
    case hotKey(HotKeyAction)
    case shortcut(AppHotKey)
    case displaySetChanged
    case wakeOrUnlock
    case dockingChanged(isDocked: Bool)
    case networkSSIDChanged(String?)
    case powerSourceChanged(AutomationPowerSource)
    case systemHealthChanged(previous: SystemHealthSnapshot, current: SystemHealthSnapshot)
    case scheduled(Date)
    case appFocused(bundleIdentifier: String)
    case windowFocused(bundleIdentifier: String?, windowTitleHash: String)
    case cursorDisplayChanged(displayID: UInt32?)
    case workspaceProfileChanged(profileID: String)
    case windowSwitcherSelection(bundleIdentifier: String?)
    case clipboardCaptured(ClipboardAutomationMetadata)
}

enum AutomationTriggerKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case shortcut
    case builtInHotKey
    case displaySetChanged
    case wakeOrUnlock
    case dockingChanged
    case networkSSID
    case powerSource
    case batteryLevel
    case thermalState
    case memoryPressure
    case freeStorage
    case networkAvailability
    case schedule
    case appFocused
    case windowFocused
    case cursorDisplayChanged
    case workspaceProfileChanged
    case windowSwitcherSelection
    case clipboardCaptured

    var id: String { rawValue }
}

extension AutomationTrigger {
    var kind: AutomationTriggerKind {
        switch self {
        case .hotKey:
            .builtInHotKey
        case .shortcut:
            .shortcut
        case .displaySetChanged:
            .displaySetChanged
        case .wakeOrUnlock:
            .wakeOrUnlock
        case .dockingChanged:
            .dockingChanged
        case .networkSSID:
            .networkSSID
        case .powerSource:
            .powerSource
        case .batteryLevel:
            .batteryLevel
        case .thermalState:
            .thermalState
        case .memoryPressure:
            .memoryPressure
        case .freeStorageBelow:
            .freeStorage
        case .networkAvailability:
            .networkAvailability
        case .schedule:
            .schedule
        case .appFocused:
            .appFocused
        case .windowFocused:
            .windowFocused
        case .cursorDisplayChanged:
            .cursorDisplayChanged
        case .workspaceProfileChanged:
            .workspaceProfileChanged
        case .windowSwitcherSelection:
            .windowSwitcherSelection
        case .clipboardCaptured:
            .clipboardCaptured
        }
    }

    static func defaultTrigger(for kind: AutomationTriggerKind) -> AutomationTrigger {
        switch kind {
        case .shortcut:
            .shortcut(.defaultAutomationRule)
        case .builtInHotKey:
            .hotKey(.displayToggle)
        case .displaySetChanged:
            .displaySetChanged
        case .wakeOrUnlock:
            .wakeOrUnlock
        case .dockingChanged:
            .dockingChanged(state: .docked)
        case .networkSSID:
            .networkSSID("Studio")
        case .powerSource:
            .powerSource(.externalPower)
        case .batteryLevel:
            .batteryLevel(thresholdPercent: 25, direction: .below, hysteresisPercent: 5)
        case .thermalState:
            .thermalState(atLeast: .serious)
        case .memoryPressure:
            .memoryPressure(atLeast: .warning)
        case .freeStorage:
            .freeStorageBelow(gigabytes: 20, hysteresisGigabytes: 2)
        case .networkAvailability:
            .networkAvailability(isAvailable: false)
        case .schedule:
            .schedule(AutomationSchedule())
        case .appFocused:
            .appFocused(bundleIdentifier: "com.apple.Safari")
        case .windowFocused:
            .windowFocused(bundleIdentifier: nil)
        case .cursorDisplayChanged:
            .cursorDisplayChanged
        case .workspaceProfileChanged:
            .workspaceProfileChanged(profileID: "workspace-local")
        case .windowSwitcherSelection:
            .windowSwitcherSelection(bundleIdentifier: nil)
        case .clipboardCaptured:
            .clipboardCaptured(kind: nil, sourceBundleIdentifier: nil)
        }
    }

    var title: String {
        switch self {
        case .hotKey(let action):
            return L10n.format("automation.trigger.hotKey", "Hotkey: %@", action.title)
        case .shortcut(let shortcut):
            return L10n.format("automation.trigger.shortcut", "Shortcut: %@", shortcut.displayTitle)
        case .displaySetChanged:
            return L10n.string("automation.trigger.displaySetChanged", "Display-Set geändert")
        case .wakeOrUnlock:
            return L10n.string("automation.trigger.wakeOrUnlock", "Wake/Unlock")
        case .dockingChanged(let state):
            return state == .docked
                ? L10n.string("automation.trigger.docked", "Monitor verbunden")
                : L10n.string("automation.trigger.undocked", "Monitor getrennt")
        case .networkSSID(let ssid):
            return L10n.format("automation.trigger.network", "WLAN: %@", ssid)
        case .powerSource(let source):
            return source == .externalPower
                ? L10n.string("automation.trigger.externalPower", "Netzteil verbunden")
                : L10n.string("automation.trigger.battery", "Batteriebetrieb")
        case .batteryLevel(let threshold, let direction, _):
            return L10n.format(
                direction == .below ? "automation.trigger.batteryBelow" : "automation.trigger.batteryAbove",
                direction == .below ? "Akku unter %.0f %%" : "Akku über %.0f %%",
                threshold
            )
        case .thermalState(let threshold):
            return L10n.format("automation.trigger.thermal", "Thermal State: mindestens %@", threshold.localizedTitle)
        case .memoryPressure(let threshold):
            return L10n.format("automation.trigger.memoryPressure", "Speicherdruck: mindestens %@", threshold.localizedTitle)
        case .freeStorageBelow(let gigabytes, _):
            return L10n.format("automation.trigger.freeStorage", "Freier Speicher unter %.0f GB", gigabytes)
        case .networkAvailability(let isAvailable):
            return isAvailable
                ? L10n.string("automation.trigger.networkAvailable", "Netzwerk verfügbar")
                : L10n.string("automation.trigger.networkUnavailable", "Netzwerk nicht verfügbar")
        case .schedule(let schedule):
            return L10n.format("automation.trigger.schedule", "Zeitplan: %02d:%02d", schedule.hour, schedule.minute)
        case .appFocused(let bundleIdentifier):
            return L10n.format("automation.trigger.appFocused", "App fokussiert: %@", bundleIdentifier)
        case .windowFocused(let bundleIdentifier):
            let identifier = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return identifier.isEmpty
                ? L10n.string("automation.trigger.windowFocusedAny", "Fenster fokussiert")
                : L10n.format("automation.trigger.windowFocused", "Fenster fokussiert: %@", identifier)
        case .cursorDisplayChanged:
            return L10n.string("automation.trigger.cursorDisplayChanged", "Cursor-Display geändert")
        case .workspaceProfileChanged:
            return L10n.string("automation.trigger.profileChanged", "Profil gewechselt")
        case .windowSwitcherSelection(let bundleIdentifier):
            let identifier = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return identifier.isEmpty
                ? L10n.string("automation.trigger.windowSwitcherSelectionAny", "Fensterwechsler-Auswahl")
                : L10n.format("automation.trigger.windowSwitcherSelection", "Fensterwechsler-Auswahl: %@", identifier)
        case .clipboardCaptured(let kind, _):
            return kind.map {
                L10n.format("automation.trigger.clipboardCapturedKind", "Zwischenablage erfasst: %@", $0.localizedTitle)
            } ?? L10n.string("automation.triggerKind.clipboardCaptured", "Zwischenablage erfasst")
        }
    }

    func matches(_ event: AutomationEvent) -> Bool {
        switch (self, event) {
        case (.hotKey(let expected), .hotKey(let actual)):
            return expected == actual
        case (.shortcut(let expected), .shortcut(let actual)):
            return expected == actual
        case (.displaySetChanged, .displaySetChanged),
             (.wakeOrUnlock, .wakeOrUnlock),
             (.cursorDisplayChanged, .cursorDisplayChanged):
            return true
        case (.dockingChanged(let state), .dockingChanged(let isDocked)):
            return (state == .docked) == isDocked
        case (.networkSSID(let expected), .networkSSIDChanged(let actual)):
            return expected.caseInsensitiveCompare(actual ?? "") == .orderedSame
        case (.powerSource(let expected), .powerSourceChanged(let actual)):
            return expected == actual
        case (.batteryLevel, .systemHealthChanged),
             (.thermalState, .systemHealthChanged),
             (.memoryPressure, .systemHealthChanged),
             (.freeStorageBelow, .systemHealthChanged),
             (.networkAvailability, .systemHealthChanged):
            return true
        case (.schedule(let schedule), .scheduled(let date)):
            return schedule.matches(date)
        case (.appFocused(let expected), .appFocused(let actual)):
            return expected.caseInsensitiveCompare(actual) == .orderedSame
        case (.windowFocused(let expected), .windowFocused(let actual, _)):
            let expectedIdentifier = expected?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if expectedIdentifier.isEmpty {
                return true
            }
            let actualIdentifier = actual?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return expectedIdentifier.caseInsensitiveCompare(actualIdentifier) == .orderedSame
        case (.workspaceProfileChanged(let expected), .workspaceProfileChanged(let actual)):
            return expected == actual
        case (.windowSwitcherSelection(let expected), .windowSwitcherSelection(let actual)):
            let expectedIdentifier = expected?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if expectedIdentifier.isEmpty {
                return true
            }
            let actualIdentifier = actual?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return expectedIdentifier.caseInsensitiveCompare(actualIdentifier) == .orderedSame
        case (.clipboardCaptured(let expectedKind, let expectedBundleID), .clipboardCaptured(let metadata)):
            guard expectedKind == nil || expectedKind == metadata.kind else { return false }
            let expectedIdentifier = expectedBundleID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !expectedIdentifier.isEmpty else { return true }
            let actualIdentifier = metadata.sourceBundleIdentifier ?? ""
            return expectedIdentifier.caseInsensitiveCompare(actualIdentifier) == .orderedSame
        default:
            return false
        }
    }
}
