import Foundation

enum PrivacyProtectionMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case hidden
    case icon
    case blurred

    var id: String { rawValue }
}

enum PrivacyRuleDisposition: String, Codable, Sendable {
    case protect
    case allow
}

struct PrivacyWindowRule: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var isEnabled: Bool
    var priority: Int
    var bundleIdentifiers: [String]
    var titlePattern: String?
    var disposition: PrivacyRuleDisposition
    var protectionMode: PrivacyProtectionMode

    init(
        id: String = UUID().uuidString,
        name: String,
        isEnabled: Bool = true,
        priority: Int = 0,
        bundleIdentifiers: [String] = [],
        titlePattern: String? = nil,
        disposition: PrivacyRuleDisposition = .protect,
        protectionMode: PrivacyProtectionMode = .icon
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.priority = priority
        self.bundleIdentifiers = bundleIdentifiers
        self.titlePattern = titlePattern
        self.disposition = disposition
        self.protectionMode = protectionMode
    }

    func normalized() -> PrivacyWindowRule {
        var next = self
        next.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if next.id.isEmpty { next.id = UUID().uuidString }
        next.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        next.priority = min(max(priority, -1_000), 1_000)
        next.bundleIdentifiers = Array(Set(bundleIdentifiers.compactMap { value in
            let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized.isEmpty ? nil : normalized
        })).sorted()
        if let titlePattern {
            let normalized = titlePattern.trimmingCharacters(in: .whitespacesAndNewlines)
            next.titlePattern = normalized.isEmpty ? nil : normalized
        }
        return next
    }
}

struct PresentationPrivacySettings: Codable, Equatable, Sendable {
    var isActive: Bool
    var expiresAt: Date?
    var neutralizesWindowSwitcher: Bool
    var hidesClipboardContent: Bool
    var pausesClipboardCapture: Bool
    var hidesSensitiveMenuItems: Bool
    var suppressesCaptureOverlays: Bool

    init(
        isActive: Bool = false,
        expiresAt: Date? = nil,
        neutralizesWindowSwitcher: Bool = true,
        hidesClipboardContent: Bool = true,
        pausesClipboardCapture: Bool = true,
        hidesSensitiveMenuItems: Bool = true,
        suppressesCaptureOverlays: Bool = true
    ) {
        self.isActive = isActive
        self.expiresAt = expiresAt
        self.neutralizesWindowSwitcher = neutralizesWindowSwitcher
        self.hidesClipboardContent = hidesClipboardContent
        self.pausesClipboardCapture = pausesClipboardCapture
        self.hidesSensitiveMenuItems = hidesSensitiveMenuItems
        self.suppressesCaptureOverlays = suppressesCaptureOverlays
    }

    func isActive(at date: Date = Date()) -> Bool {
        guard isActive else { return false }
        return expiresAt.map { $0 > date } ?? true
    }

    func normalized(at date: Date = Date()) -> PresentationPrivacySettings {
        guard isActive, expiresAt.map({ $0 <= date }) == true else { return self }
        var next = self
        next.isActive = false
        next.expiresAt = nil
        return next
    }
}

struct PrivacyGuardSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var defaultProtectionMode: PrivacyProtectionMode
    var protectsKnownSensitiveApps: Bool
    var protectsSensitiveFileNames: Bool
    var protectsTerminalAndIDEWindows: Bool
    var protectsAdministrativeWindows: Bool
    var customRules: [PrivacyWindowRule]
    var temporaryOverrideUntil: Date?
    var presentation: PresentationPrivacySettings

    init(
        isEnabled: Bool = true,
        defaultProtectionMode: PrivacyProtectionMode = .icon,
        protectsKnownSensitiveApps: Bool = true,
        protectsSensitiveFileNames: Bool = true,
        protectsTerminalAndIDEWindows: Bool = false,
        protectsAdministrativeWindows: Bool = false,
        customRules: [PrivacyWindowRule] = [],
        temporaryOverrideUntil: Date? = nil,
        presentation: PresentationPrivacySettings = PresentationPrivacySettings()
    ) {
        self.isEnabled = isEnabled
        self.defaultProtectionMode = defaultProtectionMode
        self.protectsKnownSensitiveApps = protectsKnownSensitiveApps
        self.protectsSensitiveFileNames = protectsSensitiveFileNames
        self.protectsTerminalAndIDEWindows = protectsTerminalAndIDEWindows
        self.protectsAdministrativeWindows = protectsAdministrativeWindows
        self.customRules = customRules
        self.temporaryOverrideUntil = temporaryOverrideUntil
        self.presentation = presentation
    }

    func isTemporarilyOverridden(at date: Date = Date()) -> Bool {
        temporaryOverrideUntil.map { $0 > date } ?? false
    }

    func normalized(at date: Date = Date()) -> PrivacyGuardSettings {
        var next = self
        if next.temporaryOverrideUntil.map({ $0 <= date }) == true {
            next.temporaryOverrideUntil = nil
        }
        next.presentation = presentation.normalized(at: date)

        var seenIDs = Set<String>()
        next.customRules = customRules
            .map { $0.normalized() }
            .filter { seenIDs.insert($0.id).inserted }
        return next
    }

    func sanitizedForImport() -> PrivacyGuardSettings {
        var next = normalized()
        next.temporaryOverrideUntil = nil
        next.presentation.isActive = false
        next.presentation.expiresAt = nil
        return next
    }
}

struct PrivacyWindowDescriptor: Equatable, Sendable {
    var bundleIdentifier: String?
    var windowTitle: String
    var hasSecureFieldFocus: Bool
    var isAdministrative: Bool

    init(
        bundleIdentifier: String?,
        windowTitle: String,
        hasSecureFieldFocus: Bool = false,
        isAdministrative: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.windowTitle = windowTitle
        self.hasSecureFieldFocus = hasSecureFieldFocus
        self.isAdministrative = isAdministrative
    }
}

enum PrivacyGuardDecision: Equatable, Sendable {
    case allow
    case protect(mode: PrivacyProtectionMode, reasonID: String)

    var protectionMode: PrivacyProtectionMode? {
        guard case .protect(let mode, _) = self else { return nil }
        return mode
    }
}
