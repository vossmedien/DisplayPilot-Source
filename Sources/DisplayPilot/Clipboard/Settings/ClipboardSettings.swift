import Foundation

struct ClipboardSettings: Codable, Equatable, Sendable {
    static let minimumStorageBytes: Int64 = 32 * 1_024 * 1_024
    static let maximumStorageBytes: Int64 = 20 * 1_024 * 1_024 * 1_024
    static let defaultStorageBytes: Int64 = 512 * 1_024 * 1_024
    static let defaultTextBytes = 2 * 1_024 * 1_024
    static let defaultImageBytes = 25 * 1_024 * 1_024
    static let indefinitePauseThreshold: TimeInterval = 10 * 365 * 86_400

    var isEnabled: Bool
    var hasAcceptedPrivacyDisclosure: Bool
    var pausedUntil: Date?
    var retention: ClipboardRetentionPolicy
    var maximumStorageBytes: Int64
    var maximumTextBytes: Int
    var maximumImageBytes: Int
    var ignoresConfidentialContent: Bool
    var ignoresTransientContent: Bool
    var excludedBundleIdentifiers: [String]
    var excludedPasteboardTypes: [String]
    var appRules: [ClipboardAppRule]
    var isShelfEnabled: Bool
    var shelfHotKey: AppHotKey
    var maximumShelfItems: Int
    var pastesOnSelection: Bool
    var showsSourceApplication: Bool
    /// Off by default: loading a preview contacts the copied address.
    var showsWebPreviews: Bool
    var overlayStyle: ClipboardOverlayStyle
    var cutConfirmationMode: ClipboardCutConfirmationMode
    var isOCREnabled: Bool
    var isTextExpansionEnabled: Bool
    var syncProvider: ClipboardSyncProvider
    var syncsHistory: Bool
    var syncsProtectedVaultToICloud: Bool
    var syncsProtectedVaultToDevices: Bool
    var isOnDeviceCategorizationEnabled: Bool
    var isMCPEnabled: Bool
    var agentAccess: ClipboardAgentSettings
    var storesDetectedSecretsInProtectedVault: Bool
    var smartPaste: SmartPasteSettings
    var hygiene: ClipboardHygieneSettings
    var isCustomScriptExecutionEnabled: Bool
    var customScripts: [ClipboardCustomScript]

    var canAccessHistory: Bool { isEnabled && hasAcceptedPrivacyDisclosure }
    var canCapture: Bool { canAccessHistory }

    init(
        isEnabled: Bool = false,
        hasAcceptedPrivacyDisclosure: Bool = false,
        pausedUntil: Date? = nil,
        retention: ClipboardRetentionPolicy = .oneMonth,
        maximumStorageBytes: Int64 = Self.defaultStorageBytes,
        maximumTextBytes: Int = Self.defaultTextBytes,
        maximumImageBytes: Int = Self.defaultImageBytes,
        ignoresConfidentialContent: Bool = true,
        ignoresTransientContent: Bool = true,
        excludedBundleIdentifiers: [String] = Self.defaultExcludedBundleIdentifiers,
        excludedPasteboardTypes: [String] = [],
        appRules: [ClipboardAppRule] = [],
        isShelfEnabled: Bool = true,
        shelfHotKey: AppHotKey = .defaultClipboardShelf,
        maximumShelfItems: Int = 30,
        pastesOnSelection: Bool = true,
        showsSourceApplication: Bool = true,
        showsWebPreviews: Bool = false,
        overlayStyle: ClipboardOverlayStyle = .compact,
        cutConfirmationMode: ClipboardCutConfirmationMode = .visual,
        isOCREnabled: Bool = false,
        isTextExpansionEnabled: Bool = false,
        isSyncEnabled: Bool = false,
        syncProvider: ClipboardSyncProvider? = nil,
        syncsHistory: Bool = false,
        syncsProtectedVaultToICloud: Bool = false,
        syncsProtectedVaultToDevices: Bool = false,
        isOnDeviceCategorizationEnabled: Bool = false,
        isMCPEnabled: Bool = false,
        agentAccess: ClipboardAgentSettings = ClipboardAgentSettings(),
        storesDetectedSecretsInProtectedVault: Bool = false,
        smartPaste: SmartPasteSettings = SmartPasteSettings(),
        hygiene: ClipboardHygieneSettings = ClipboardHygieneSettings(),
        isCustomScriptExecutionEnabled: Bool = false,
        customScripts: [ClipboardCustomScript] = []
    ) {
        self.isEnabled = isEnabled
        self.hasAcceptedPrivacyDisclosure = hasAcceptedPrivacyDisclosure
        self.pausedUntil = pausedUntil
        self.retention = retention
        self.maximumStorageBytes = maximumStorageBytes
        self.maximumTextBytes = maximumTextBytes
        self.maximumImageBytes = maximumImageBytes
        self.ignoresConfidentialContent = ignoresConfidentialContent
        self.ignoresTransientContent = ignoresTransientContent
        self.excludedBundleIdentifiers = excludedBundleIdentifiers
        self.excludedPasteboardTypes = excludedPasteboardTypes
        self.appRules = appRules
        self.isShelfEnabled = isShelfEnabled
        self.shelfHotKey = shelfHotKey
        self.maximumShelfItems = maximumShelfItems
        self.pastesOnSelection = pastesOnSelection
        self.showsSourceApplication = showsSourceApplication
        self.showsWebPreviews = showsWebPreviews
        self.overlayStyle = overlayStyle
        self.cutConfirmationMode = cutConfirmationMode
        self.isOCREnabled = isOCREnabled
        self.isTextExpansionEnabled = isTextExpansionEnabled
        self.syncProvider = syncProvider ?? (isSyncEnabled ? .iCloud : .disabled)
        self.syncsHistory = syncsHistory
        self.syncsProtectedVaultToICloud = syncsProtectedVaultToICloud
        self.syncsProtectedVaultToDevices = syncsProtectedVaultToDevices
        self.isOnDeviceCategorizationEnabled = isOnDeviceCategorizationEnabled
        self.isMCPEnabled = isMCPEnabled
        self.agentAccess = agentAccess
        self.storesDetectedSecretsInProtectedVault = storesDetectedSecretsInProtectedVault
        self.smartPaste = smartPaste
        self.hygiene = hygiene
        self.isCustomScriptExecutionEnabled = isCustomScriptExecutionEnabled
        self.customScripts = customScripts
    }

    func canCapture(at date: Date) -> Bool {
        canAccessHistory && !(pausedUntil.map { $0 > date } ?? false)
    }

    func isPausedIndefinitely(relativeTo date: Date) -> Bool {
        pausedUntil.map { $0.timeIntervalSince(date) > Self.indefinitePauseThreshold } ?? false
    }

    func normalized() -> ClipboardSettings {
        var value = self
        value.maximumStorageBytes = min(max(maximumStorageBytes, Self.minimumStorageBytes), Self.maximumStorageBytes)
        value.maximumTextBytes = min(max(maximumTextBytes, 1_024), 20 * 1_024 * 1_024)
        value.maximumImageBytes = min(max(maximumImageBytes, 1_024), 250 * 1_024 * 1_024)
        value.maximumShelfItems = min(max(maximumShelfItems, 10), 100)
        value.excludedBundleIdentifiers = Self.normalizedIdentifiers(excludedBundleIdentifiers)
        value.excludedPasteboardTypes = Self.normalizedIdentifiers(excludedPasteboardTypes)
        value.appRules = Self.normalizedAppRules(appRules)
        value.smartPaste = smartPaste.normalized()
        value.hygiene = hygiene.normalized()
        var normalizedScripts: [ClipboardCustomScript] = []
        var seenScriptIDs: Set<String> = []
        for script in customScripts.prefix(ClipboardCustomScript.maximumCount) {
            guard let normalized = script.normalized(),
                  seenScriptIDs.insert(normalized.id).inserted
            else { continue }
            normalizedScripts.append(normalized)
        }
        value.customScripts = normalizedScripts
        if !value.hasAcceptedPrivacyDisclosure {
            value.isEnabled = false
            value.syncProvider = .disabled
            value.syncsProtectedVaultToICloud = false
            value.syncsProtectedVaultToDevices = false
        }
        if !value.syncProvider.isEnabled { value.syncsHistory = false }
        return value
    }

    var isSyncEnabled: Bool {
        get { syncProvider.isEnabled }
        set { syncProvider = newValue ? .iCloud : .disabled }
    }

    func syncsProtectedVault(for provider: ClipboardSyncProvider) -> Bool {
        switch provider {
        case .disabled: false
        case .iCloud: syncsProtectedVaultToICloud
        case .displayPilotDevices: syncsProtectedVaultToDevices
        }
    }

    func appRule(for bundleIdentifier: String?) -> ClipboardAppRule? {
        guard let bundleIdentifier else { return nil }
        return appRules
            .filter { $0.matches(bundleIdentifier: bundleIdentifier) }
            .max { $0.bundleIdentifier.count < $1.bundleIdentifier.count }
    }

    func isApplicationExcluded(_ bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        let candidate = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return excludedBundleIdentifiers.contains { value in
            let excluded = value.lowercased()
            return candidate == excluded || candidate.hasPrefix(excluded + ".")
        }
    }

    func allowsShelfShortcut(in bundleIdentifier: String?) -> Bool {
        appRule(for: bundleIdentifier)?.allowsShelfShortcut ?? true
    }

    static let defaultExcludedBundleIdentifiers = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.apple.KeychainAccess",
        "com.apple.Passwords",
        "com.bitwarden.desktop",
        "com.dashlane.Dashlane",
        "com.lastpass.LastPass",
        "com.protonpass.macos",
        "in.sinew.Enpass-Desktop",
        "org.keepassxc.keepassxc"
    ]

    private static func normalizedIdentifiers(_ values: [String]) -> [String] {
        Array(Set(values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
    }

    private static func normalizedAppRules(_ values: [ClipboardAppRule]) -> [ClipboardAppRule] {
        var rulesByIdentifier: [String: ClipboardAppRule] = [:]
        for value in values {
            guard let normalized = value.normalized() else { continue }
            rulesByIdentifier[normalized.bundleIdentifier] = normalized
        }
        return rulesByIdentifier.values.sorted {
            let comparison = $0.displayName.localizedCaseInsensitiveCompare($1.displayName)
            return comparison == .orderedSame
                ? $0.bundleIdentifier < $1.bundleIdentifier
                : comparison == .orderedAscending
        }
    }

    static func normalizedRules(_ values: [ClipboardAppRule]) -> [ClipboardAppRule] {
        normalizedAppRules(values)
    }

    enum CodingKeys: String, CodingKey {
        case isEnabled, hasAcceptedPrivacyDisclosure, pausedUntil, retention, maximumStorageBytes
        case maximumTextBytes, maximumImageBytes, ignoresConfidentialContent, ignoresTransientContent
        case excludedBundleIdentifiers, excludedPasteboardTypes, appRules, isShelfEnabled, shelfHotKey, maximumShelfItems
        case pastesOnSelection, showsSourceApplication, showsWebPreviews, overlayStyle, cutConfirmationMode, isOCREnabled
        case isTextExpansionEnabled, syncProvider, syncsHistory
        case syncsProtectedVaultToICloud, syncsProtectedVaultToDevices
        case isOnDeviceCategorizationEnabled, isMCPEnabled, agentAccess
        case storesDetectedSecretsInProtectedVault, smartPaste, hygiene
        case isCustomScriptExecutionEnabled, customScripts
    }
}
