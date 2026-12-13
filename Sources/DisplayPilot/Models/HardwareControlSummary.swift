import Foundation

enum HardwareControlSummary {
    static let defaultKinds: [DisplayCapability] = [
        .brightness,
        .volume,
        .inputSwitching,
        .power
    ]

    static func capabilities(
        device: DisplayHardwareDevice?,
        fallback: (DisplayCapability) -> DisplayHardwareCapability,
        kinds: [DisplayCapability] = defaultKinds
    ) -> [DisplayHardwareCapability] {
        kinds.map { kind in
            device?.capability(kind) ?? fallback(kind)
        }
    }
}
