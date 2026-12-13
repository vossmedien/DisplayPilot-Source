import Foundation

enum SettingsDisplayFilters {
    static func connectedPhysicalPowerDisplays(from displays: [DimmableDisplay]) -> [DimmableDisplay] {
        displays.filter { !$0.isBuiltIn && DisplayIdentity.knownIdentity(for: $0) != .lg }
    }
}
