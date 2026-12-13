import Foundation

struct PrivacyGuardPolicy: Sendable {
    private static let sensitiveApplicationBundleIdentifiers: Set<String> = [
        "2bua8c4s2c.com.agilebits.onepassword7-helper",
        "com.1password.1password",
        "com.apple.keychainaccess",
        "com.bitwarden.desktop",
        "com.dashlane.dashlanephonefinal",
        "com.enpass.enpass",
        "com.keepersecurity.keeperpasswordmanager",
        "com.lastpass.lastpass",
        "ch.protonmail.protonpass"
    ]

    private static let terminalAndIDEBundleIdentifiers: Set<String> = [
        "com.apple.terminal",
        "com.googlecode.iterm2",
        "com.jetbrains.intellij",
        "com.jetbrains.phpstorm",
        "com.microsoft.vscode",
        "dev.warp.warp-stable"
    ]

    private static let sensitiveTitlePattern = #"(?i)(^|[\s/\\—–-])\.env(?:\.[a-z0-9_-]+)?(?=$|[\s/\\—–-])|(?:password|passwort|credential|secret|token|api[\s_-]?key)"#

    let settings: PrivacyGuardSettings
    let now: Date

    init(settings: PrivacyGuardSettings, now: Date = Date()) {
        self.settings = settings.normalized(at: now)
        self.now = now
    }

    func decision(for descriptor: PrivacyWindowDescriptor) -> PrivacyGuardDecision {
        if settings.presentation.isActive(at: now), settings.presentation.neutralizesWindowSwitcher {
            return .protect(mode: .icon, reasonID: "presentation-mode")
        }

        guard settings.isEnabled, !settings.isTemporarilyOverridden(at: now) else { return .allow }
        if descriptor.hasSecureFieldFocus {
            return .protect(mode: .hidden, reasonID: "secure-field")
        }

        for rule in settings.customRules
            .filter(\.isEnabled)
            .sorted(by: Self.rulePrecedes) where Self.matches(rule, descriptor: descriptor) {
            switch rule.disposition {
            case .allow:
                return .allow
            case .protect:
                return .protect(mode: rule.protectionMode, reasonID: "custom-rule:\(rule.id)")
            }
        }

        let bundleIdentifier = descriptor.bundleIdentifier?.lowercased()
        if settings.protectsKnownSensitiveApps,
           bundleIdentifier.map(Self.sensitiveApplicationBundleIdentifiers.contains) == true {
            return .protect(mode: settings.defaultProtectionMode, reasonID: "known-sensitive-app")
        }
        if settings.protectsSensitiveFileNames,
           Self.matches(pattern: Self.sensitiveTitlePattern, text: descriptor.windowTitle) {
            return .protect(mode: settings.defaultProtectionMode, reasonID: "sensitive-window-title")
        }
        if settings.protectsTerminalAndIDEWindows,
           bundleIdentifier.map(Self.terminalAndIDEBundleIdentifiers.contains) == true {
            return .protect(mode: settings.defaultProtectionMode, reasonID: "terminal-or-ide")
        }
        if settings.protectsAdministrativeWindows, descriptor.isAdministrative {
            return .protect(mode: settings.defaultProtectionMode, reasonID: "administrative-window")
        }
        return .allow
    }

    private static func rulePrecedes(_ lhs: PrivacyWindowRule, _ rhs: PrivacyWindowRule) -> Bool {
        if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
        return lhs.id < rhs.id
    }

    private static func matches(_ rule: PrivacyWindowRule, descriptor: PrivacyWindowDescriptor) -> Bool {
        let normalized = rule.normalized()
        guard !normalized.bundleIdentifiers.isEmpty || normalized.titlePattern != nil else { return false }
        if !normalized.bundleIdentifiers.isEmpty {
            guard let bundleIdentifier = descriptor.bundleIdentifier?.lowercased(),
                  normalized.bundleIdentifiers.contains(where: { bundlePattern in
                      if bundlePattern.hasSuffix(".*") {
                          return bundleIdentifier.hasPrefix(String(bundlePattern.dropLast()))
                      }
                      return bundleIdentifier == bundlePattern
                  })
            else { return false }
        }
        if let titlePattern = normalized.titlePattern,
           !matches(pattern: titlePattern, text: descriptor.windowTitle) {
            return false
        }
        return true
    }

    private static func matches(pattern: String, text: String) -> Bool {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.firstMatch(in: text, range: range) != nil
    }
}
