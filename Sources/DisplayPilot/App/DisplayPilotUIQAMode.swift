import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// An internal-only, explicitly requested runtime used for installed UI QA.
/// It never reads the real pasteboard, production clipboard database, vault,
/// sync settings or Keychain-backed clipboard key.
@MainActor
struct DisplayPilotUIQAMode {
    private static let argumentPrefix = "--ui-qa-root="
    private static let shelfLimitArgumentPrefix = "--ui-qa-shelf-limit="
    private static let secureInputArgument = "--ui-qa-secure-input-enabled"
    private static let systemHealthArgumentPrefix = "--ui-qa-system-health="
    private static let windowTabsArgument = "--ui-qa-window-tabs-enabled"
    static let seedVersion = "clipboard-shelf-v6"

    let rootDirectory: URL
    let identifier: String
    let shelfItemLimit: Int
    let simulatesSecureInput: Bool
    let systemHealthScenario: DisplayPilotUIQASystemHealthScenario?
    let enablesWindowTabs: Bool

    static func resolve(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        profile: DistributionProfile = .current,
        bundle: Bundle = .main
    ) -> DisplayPilotUIQAMode? {
        guard InternalRuntimeAccessPolicy.allows(profile: profile, bundle: bundle),
              let argument = arguments.first(where: { $0.hasPrefix(argumentPrefix) })
        else { return nil }
        let rawPath = String(argument.dropFirst(argumentPrefix.count))
        guard rawPath.hasPrefix("/") else { return nil }
        let standardizedRoot = URL(fileURLWithPath: rawPath, isDirectory: true)
            .standardizedFileURL
        let standardizedPath = standardizedRoot.path
        // Foundation only resolves `/private/tmp` to `/tmp` when the complete
        // descendant already exists. Without this lexical alias normalization,
        // a first launch and a relaunch can address different QA suites after
        // the fixture root is created in between.
        let stableTemporaryPath: String
        if standardizedPath == "/private/tmp" {
            stableTemporaryPath = "/tmp"
        } else if standardizedPath.hasPrefix("/private/tmp/") {
            stableTemporaryPath = String(standardizedPath.dropFirst("/private".count))
        } else {
            stableTemporaryPath = standardizedPath
        }
        let root = URL(fileURLWithPath: stableTemporaryPath, isDirectory: true)
            .resolvingSymlinksInPath()
        let path = root.path
        guard path.hasPrefix("/private/tmp/displaypilot-ui-qa-") ||
                path.hasPrefix("/tmp/displaypilot-ui-qa-")
        else { return nil }
        let digest = SHA256.hash(data: Data(path.utf8))
        let identifier = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        let requestedLimit = arguments
            .first(where: { $0.hasPrefix(shelfLimitArgumentPrefix) })
            .flatMap { Int($0.dropFirst(shelfLimitArgumentPrefix.count)) }
        let shelfItemLimit = min(max(requestedLimit ?? 100, 1), 100)
        let requestedHealthScenario = arguments
            .first(where: { $0.hasPrefix(systemHealthArgumentPrefix) })
            .flatMap {
                DisplayPilotUIQASystemHealthScenario(
                    rawValue: String($0.dropFirst(systemHealthArgumentPrefix.count))
                )
            }
        return DisplayPilotUIQAMode(
            rootDirectory: root,
            identifier: identifier,
            shelfItemLimit: shelfItemLimit,
            simulatesSecureInput: arguments.contains(secureInputArgument),
            systemHealthScenario: requestedHealthScenario,
            enablesWindowTabs: arguments.contains(windowTabsArgument)
        )
    }

    func makeSettingsStore(profile: DistributionProfile) -> DisplayPilotSettingsStore {
        let suite = "\(profile.bundleIdentifier).uiqa.\(identifier)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        let hasPersistedSettings = defaults.data(forKey: DefaultsKey.settings) != nil
        let store = DisplayPilotSettingsStore(
            defaults: defaults,
            localDevice: LocalDeviceIdentity(
                identifier: "uiqa-\(identifier)",
                name: "DisplayPilot UI QA"
            ),
            secureStore: VolatileSecureSettingsStore(),
            initializesFeatureSetup: ProcessInfo.processInfo.arguments.contains("--ui-qa-onboarding")
        )
        if ProcessInfo.processInfo.arguments.contains("--ui-qa-onboarding") { return store }
        store.mutateSettings { settings in
            // Isolation guarantees remain authoritative on every QA launch.
            // Product-facing fixture defaults, however, are seeded only once
            // so lifecycle and persistence flows can survive a real restart.
            settings.clipboard.hasAcceptedPrivacyDisclosure = true
            settings.clipboard.pausedUntil = nil
            settings.clipboard.pastesOnSelection = false
            settings.clipboard.syncProvider = .disabled
            settings.clipboard.syncsHistory = false
            settings.clipboard.isMCPEnabled = false
            settings.clipboard.storesDetectedSecretsInProtectedVault = true
            if !hasPersistedSettings {
                settings.clipboard.isEnabled = true
                settings.clipboard.isShelfEnabled = true
                settings.clipboard.maximumShelfItems = shelfItemLimit
                settings.clipboard.showsSourceApplication = true
                settings.clipboard.overlayStyle = .preview
                settings.clipboard.smartPaste = SmartPasteSettings()
                settings.clipboard.isCustomScriptExecutionEnabled = true
                settings.clipboard.customScripts = [
                    ClipboardCustomScript(
                        id: "uiqa-script-javascript-uppercase",
                        name: "QA JavaScript Großschreibung",
                        language: .javaScript,
                        source: "return \"JS: \" + input.toUpperCase();"
                    ),
                    ClipboardCustomScript(
                        id: "uiqa-script-shell-uppercase",
                        name: "QA Shell Großschreibung",
                        language: .shell,
                        source: "printf 'SH: '; tr '[:lower:]' '[:upper:]'"
                    )
                ]
                settings.windowManagement.isWindowShakeEnabled = true
                settings.windowManagement.isWindowActionClickEnabled = true
                settings.commandPalette.isQuickPanelEnabled = true
                settings.commandPalette.favoriteCommandIDs = [
                    "clipboard.cleanURL",
                    "settings.clipboard",
                    "privacy.toggle"
                ]
            }
            if enablesWindowTabs {
                settings.windowManagement.isWindowTabGroupsEnabled = true
                settings.windowManagement.showsWindowTabStrip = true
                settings.windowManagement.capturesManualWindowTabGroupFrame = true
                settings.windowManagement.isWindowTabGroupDragMergeEnabled = true
                settings.windowManagement.windowTabGroupDragActivationModifier = .command
            }
            if systemHealthScenario == .batteryCrossing {
                settings.featureOverridesByID[DisplayPilotFeatureID.systemHealth.rawValue] = true
                let rule = AutomationRule(
                    id: "uiqa-system-health-battery-crossing",
                    name: "QA Akku-Schwelle",
                    isEnabled: true,
                    trigger: .batteryLevel(
                        thresholdPercent: 20,
                        direction: .below,
                        hysteresisPercent: 5
                    ),
                    actions: [.openClipboardShelf],
                    debounceMilliseconds: 0,
                    cooldownMilliseconds: AutomationRule.defaultSystemHealthCooldownMilliseconds
                )
                if let index = settings.automation.rules.firstIndex(where: { $0.id == rule.id }) {
                    settings.automation.rules[index] = rule
                } else {
                    settings.automation.rules.append(rule)
                }
                settings.automation.selectedRuleID = rule.id
            }
        }
        store.persist()
        return store
    }

}
