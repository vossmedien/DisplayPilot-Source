import Foundation

extension AltTabPreferenceImporter {
    static func hasImportablePreferences(in domain: [String: Any]) -> Bool {
        intValue(domain["appearanceStyle"]) != nil ||
            intValue(domain["appearanceSize"]) != nil ||
            intValue(domain["showOnScreen"]) != nil ||
            intValue(domain["windowOrder"]) != nil ||
            boolValue(domain["hideWindowlessApps"]) != nil ||
            boolValue(domain["previewFocusedWindow"]) != nil ||
            intValue(domain["shortcutCount"]) != nil
    }

    static func intValue(_ value: Any?) -> Int? {
        if let value = value as? Int {
            return value
        }

        if let value = value as? NSNumber {
            return value.intValue
        }

        if let value = value as? String {
            return Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return nil
    }

    static func boolValue(_ value: Any?) -> Bool? {
        if let value = value as? Bool {
            return value
        }

        if let value = value as? NSNumber {
            return value.boolValue
        }

        guard let value = value as? String else {
            return nil
        }

        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes", "y":
            return true
        case "false", "0", "no", "n":
            return false
        default:
            return nil
        }
    }

    static func appearanceStyle(forAltTabValue value: Int) -> WindowSwitcherAppearanceStyle {
        switch value {
        case 1:
            .appIcons
        case 2:
            .titleList
        default:
            .thumbnails
        }
    }

    static func thumbnailSize(forAltTabValue value: Int) -> WindowSwitcherThumbnailSize {
        switch value {
        case 0:
            .compact
        case 2:
            .large
        default:
            .regular
        }
    }

    static func screenScope(forAltTabValue value: Int) -> WindowSwitcherScreenScope {
        switch value {
        case 1:
            .cursorDisplay
        case 2:
            .focusedDisplay
        default:
            .allDisplays
        }
    }

    static func ordering(forAltTabValue value: Int) -> WindowSwitcherOrdering {
        switch value {
        case 1:
            .appGrouped
        case 3:
            .title
        default:
            .recentlyFocused
        }
    }

    static func installedVersion() -> String? {
        let url = URL(fileURLWithPath: "/Applications/AltTab.app/Contents/Info.plist")
        guard
            let data = try? Data(contentsOf: url),
            let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
            let dictionary = plist as? [String: Any]
        else {
            return nil
        }

        return dictionary["CFBundleShortVersionString"] as? String
    }
}
