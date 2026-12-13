import Foundation

struct DiagnosticsReport: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let generatedAt: String
    let redaction: DiagnosticsRedactionSummary
    var health: DiagnosticsHealthSummary? = nil
    let security: DiagnosticsSecuritySummary?
    let app: DiagnosticsAppInfo
    let system: DiagnosticsSystemInfo
    let release: DiagnosticsReleaseSummary
    let permissions: [DiagnosticsPermission]
    let displays: [DiagnosticsDisplay]
    let ddcBridge: [DiagnosticsDDCBridge]
    let compatibility: DiagnosticsCompatibilitySummary
    let input: DiagnosticsInputSummary
    let profiles: DiagnosticsProfileSummary
    let windows: DiagnosticsWindowSummary
    let mediaKeys: DiagnosticsMediaKeySummary
    let windowSwitcher: DiagnosticsWindowSwitcherSummary
    let automation: DiagnosticsAutomationSummary
    let lastEvents: [DiagnosticsEvent]
    let extensions: DiagnosticsExtensionSummary?
    var features: DiagnosticsFeatureSummary? = nil
    var systemHealth: DiagnosticsSystemHealthSummary? = nil
}

struct DiagnosticsSystemHealthSummary: Codable, Equatable, Sendable {
    let monitoringActive: Bool
    let activeDemand: [String]
    let batteryLevelPercent: Double?
    let powerSource: String?
    let thermalState: String?
    let memoryPressure: String?
    let freeStorageBytes: Int64?
    let networkAvailable: Bool?
    let networkInterfaceClass: String?
}

struct DiagnosticsFeatureSummary: Codable, Equatable, Sendable {
    let registeredCount: Int
    let enabledCount: Int
    let backgroundActiveCount: Int
    let items: [DiagnosticsFeatureItem]
}

struct DiagnosticsFeatureItem: Codable, Equatable, Sendable {
    let id: String
    let enabled: Bool
    let runtimeState: String
    let energyProfile: String
    let activeResources: [String]
    var declaredResources: [String]? = nil
    var resourcesObserved: Bool? = nil
    let permissionUses: [String]
    var counters: [String: Int]? = nil
}

struct DiagnosticsExtensionSummary: Codable, Equatable, Sendable {
    let registeredCount: Int
    let enabledCount: Int
    let shortcutConflictCount: Int
    let protectedVaultEnabled: Bool
    let items: [DiagnosticsExtensionItem]
}

struct DiagnosticsExtensionItem: Codable, Equatable, Sendable {
    let id: String
    let enabled: Bool
    let runtimeState: String
    let commandCount: Int
    let grantedCapabilities: [String]
}

struct DiagnosticsSecuritySummary: Codable, Equatable, Sendable {
    let keychainClientKeyConfigured: Bool
    let webOSTrustBindingState: String
    let webOSSecureTransportEnabled: Bool
    let advancedCommandActionsEnabled: Bool
    let structuredCommandActionCount: Int
    let legacyCommandReviewCount: Int
    let appSandboxEnabled: Bool
    let appSandboxReason: String
}

struct DiagnosticsRedactionSummary: Codable, Equatable, Sendable {
    let clientKeysAndTokens: String
    let hostsAndIPs: String
    let macAddresses: String
    let displayIdentifiers: String
    let profileNamesAndIDs: String
    let hardwareSerials: String
    let frames: String
    let audio: String
    let transcripts: String
    let fileNames: String
    let providerAPIKeys: String
    let hubShareTokens: String

    static let current = DiagnosticsRedactionSummary(
        clientKeysAndTokens: "redacted",
        hostsAndIPs: "redacted",
        macAddresses: "redacted",
        displayIdentifiers: "fingerprinted",
        profileNamesAndIDs: "redacted-or-fingerprinted",
        hardwareSerials: "fingerprinted",
        frames: "excluded",
        audio: "excluded",
        transcripts: "excluded",
        fileNames: "excluded",
        providerAPIKeys: "excluded",
        hubShareTokens: "excluded"
    )
}

struct DiagnosticsAppInfo: Codable, Equatable, Sendable {
    let bundleIdentifier: String
    let version: String
    let build: String
}

struct DiagnosticsSystemInfo: Codable, Equatable, Sendable {
    let osVersion: String
    let localeIdentifier: String
}

struct DiagnosticsPermission: Codable, Equatable, Sendable {
    let id: String
    let title: String
    let state: String
    let technicalDetail: String
}

struct DiagnosticsDisplay: Codable, Equatable, Sendable {
    let id: String
    let persistentID: String?
    let label: String
    let isBuiltIn: Bool
    let frame: String
    let currentMode: String?
    let refreshRate: String?
    let scaleKind: String?
    let hdr: String?
    let hdrMode: String?
    let capabilities: [DiagnosticsCapability]
}

struct DiagnosticsCapability: Codable, Equatable, Sendable {
    let kind: String
    let state: String
    let backend: String
    let detail: String
}

struct DiagnosticsDDCBridge: Codable, Equatable, Sendable {
    let displayID: String
    let state: String
    let detail: String
    let busCount: UInt32
    let hardwareID: String
}

struct DiagnosticsCompatibilitySummary: Codable, Equatable, Sendable {
    let overallState: String
    let externalDisplayCount: Int
    let readyDisplayCount: Int
    let partialDisplayCount: Int
    let unsupportedDisplayCount: Int
    let displays: [DiagnosticsDisplayCompatibility]
    let notes: [String]
    let qaChecks: [DiagnosticsQACheck]
}

struct DiagnosticsDisplayCompatibility: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let label: String
    let state: String
    let isBuiltIn: Bool
    let inputBackend: String?
    let ddcState: String
    let brightnessBackend: String
    let volumeState: String
    let volumeBackend: String
    let inputSwitchingState: String
    let powerState: String
    let scalingState: String
    let notes: [String]
}

struct DiagnosticsQACheck: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let level: String
    let title: String
    let detail: String
}
