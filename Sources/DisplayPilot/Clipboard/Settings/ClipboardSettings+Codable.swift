import Foundation

extension ClipboardSettings {
    private enum LegacyCodingKeys: String, CodingKey {
        case isSyncEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ClipboardSettings()
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? defaults.isEnabled
        hasAcceptedPrivacyDisclosure = try container.decodeIfPresent(Bool.self, forKey: .hasAcceptedPrivacyDisclosure) ?? false
        pausedUntil = try container.decodeIfPresent(Date.self, forKey: .pausedUntil)
        retention = try container.decodeIfPresent(ClipboardRetentionPolicy.self, forKey: .retention) ?? defaults.retention
        maximumStorageBytes = try container.decodeIfPresent(Int64.self, forKey: .maximumStorageBytes) ?? defaults.maximumStorageBytes
        maximumTextBytes = try container.decodeIfPresent(Int.self, forKey: .maximumTextBytes) ?? defaults.maximumTextBytes
        maximumImageBytes = try container.decodeIfPresent(Int.self, forKey: .maximumImageBytes) ?? defaults.maximumImageBytes
        ignoresConfidentialContent = try container.decodeIfPresent(Bool.self, forKey: .ignoresConfidentialContent) ?? true
        ignoresTransientContent = try container.decodeIfPresent(Bool.self, forKey: .ignoresTransientContent) ?? true
        excludedBundleIdentifiers = try container.decodeIfPresent([String].self, forKey: .excludedBundleIdentifiers)
            ?? defaults.excludedBundleIdentifiers
        excludedPasteboardTypes = try container.decodeIfPresent([String].self, forKey: .excludedPasteboardTypes) ?? []
        appRules = try container.decodeIfPresent([ClipboardAppRule].self, forKey: .appRules) ?? []
        isShelfEnabled = try container.decodeIfPresent(Bool.self, forKey: .isShelfEnabled) ?? true
        shelfHotKey = try container.decodeIfPresent(AppHotKey.self, forKey: .shelfHotKey) ?? .defaultClipboardShelf
        maximumShelfItems = try container.decodeIfPresent(Int.self, forKey: .maximumShelfItems) ?? 30
        pastesOnSelection = try container.decodeIfPresent(Bool.self, forKey: .pastesOnSelection) ?? true
        showsSourceApplication = try container.decodeIfPresent(Bool.self, forKey: .showsSourceApplication) ?? true
        showsWebPreviews = try container.decodeIfPresent(Bool.self, forKey: .showsWebPreviews) ?? false
        overlayStyle = try container.decodeIfPresent(ClipboardOverlayStyle.self, forKey: .overlayStyle) ?? defaults.overlayStyle
        cutConfirmationMode = try container.decodeIfPresent(
            ClipboardCutConfirmationMode.self,
            forKey: .cutConfirmationMode
        ) ?? .visual
        isOCREnabled = try container.decodeIfPresent(Bool.self, forKey: .isOCREnabled) ?? false
        isTextExpansionEnabled = try container.decodeIfPresent(Bool.self, forKey: .isTextExpansionEnabled) ?? false
        let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
        let legacySyncEnabled = try legacy.decodeIfPresent(Bool.self, forKey: .isSyncEnabled) ?? false
        syncProvider = try container.decodeIfPresent(ClipboardSyncProvider.self, forKey: .syncProvider)
            ?? (legacySyncEnabled ? .iCloud : .disabled)
        syncsHistory = try container.decodeIfPresent(Bool.self, forKey: .syncsHistory) ?? false
        syncsProtectedVaultToICloud = try container.decodeIfPresent(
            Bool.self, forKey: .syncsProtectedVaultToICloud
        ) ?? false
        syncsProtectedVaultToDevices = try container.decodeIfPresent(
            Bool.self, forKey: .syncsProtectedVaultToDevices
        ) ?? false
        isOnDeviceCategorizationEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .isOnDeviceCategorizationEnabled
        ) ?? false
        isMCPEnabled = try container.decodeIfPresent(Bool.self, forKey: .isMCPEnabled) ?? false
        agentAccess = try container.decodeIfPresent(ClipboardAgentSettings.self, forKey: .agentAccess)
            ?? ClipboardAgentSettings()
        storesDetectedSecretsInProtectedVault = try container.decodeIfPresent(
            Bool.self,
            forKey: .storesDetectedSecretsInProtectedVault
        ) ?? false
        smartPaste = try container.decodeIfPresent(SmartPasteSettings.self, forKey: .smartPaste) ?? SmartPasteSettings()
        hygiene = try container.decodeIfPresent(
            ClipboardHygieneSettings.self,
            forKey: .hygiene
        ) ?? ClipboardHygieneSettings()
        isCustomScriptExecutionEnabled = try container.decodeIfPresent(
            Bool.self,
            forKey: .isCustomScriptExecutionEnabled
        ) ?? false
        customScripts = try container.decodeIfPresent(
            [ClipboardCustomScript].self,
            forKey: .customScripts
        ) ?? []
    }
}
