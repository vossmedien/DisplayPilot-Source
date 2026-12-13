import Foundation

/// External URLs only select a settings page. Legacy CLI parsing remains in
/// SettingsNavigationPolicy; its prefix normalization is never applied to URLs.
enum SettingsURLNavigation {
    static func scheme(for flavor: DistributionFlavor) -> String? {
        switch flavor {
        case .direct: "displaypilot"
        case .internal: "displaypilot-internal"
        case .qa: "displaypilot-qa"
        case .appStore: nil
        }
    }

    static func section(for urls: [URL], expectedScheme: String) -> SettingsSection? {
        guard urls.count == 1, let url = urls.first else { return nil }
        return section(for: url, expectedScheme: expectedScheme)
    }

    static func section(for url: URL, expectedScheme: String) -> SettingsSection? {
        guard ["displaypilot", "displaypilot-internal", "displaypilot-qa"].contains(expectedScheme),
              url.baseURL == nil,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == expectedScheme,
              components.host == "settings",
              components.user == nil, components.password == nil, components.port == nil,
              components.query == nil, components.fragment == nil,
              components.percentEncodedPath.hasPrefix("/")
        else { return nil }

        let sectionName = String(components.percentEncodedPath.dropFirst())
        guard !sectionName.isEmpty,
              sectionName.utf8.allSatisfy({ byte in
                  (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte)
              }),
              url.absoluteString == "\(expectedScheme)://settings/\(sectionName)"
        else { return nil }
        // A single unescaped alphanumeric token cannot contain a legacy URL
        // prefix, nested route, operation, or parameter.
        return SettingsNavigationPolicy.resolveDeepLink(sectionName)
    }
}
