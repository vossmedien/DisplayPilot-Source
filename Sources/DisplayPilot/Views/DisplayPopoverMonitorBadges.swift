import Foundation

enum DisplayCapabilityBadgePolicy {
    static let visibleLimit = 4
    static let prioritizedCapabilities: [DisplayCapability] = [
        .scaling,
        .brightness,
        .volume,
        .inputSwitching,
        .ddc,
        .webOS,
        .power
    ]

    static func badges(
        for hardwareDevice: DisplayHardwareDevice?,
        titleProvider: (DisplayCapability) -> String
    ) -> [DisplayCapabilityBadge] {
        guard let hardwareDevice else {
            return [
                DisplayCapabilityBadge(
                    title: "macOS",
                    systemImage: "display",
                    style: .neutral
                )
            ]
        }

        let badges = prioritizedCapabilities.compactMap { capability -> DisplayCapabilityBadge? in
            guard let state = hardwareDevice.capability(capability)?.state else {
                return nil
            }

            switch state {
            case .supported:
                return DisplayCapabilityBadge(
                    title: titleProvider(capability),
                    systemImage: systemImage(for: capability),
                    style: .accent
                )
            case .experimental:
                return DisplayCapabilityBadge(
                    title: titleProvider(capability),
                    systemImage: systemImage(for: capability),
                    style: .warning
                )
            case .unsupported, .unavailable, .unknown:
                return nil
            }
        }

        return Array(badges.prefix(visibleLimit))
    }

    static func systemImage(for capability: DisplayCapability) -> String {
        switch capability {
        case .layout:
            "rectangle.connected.to.line.below"
        case .scaling:
            "slider.horizontal.3"
        case .refreshRate:
            "speedometer"
        case .hdr:
            "circle.lefthalf.filled"
        case .brightness:
            "sun.max.fill"
        case .contrast:
            "circle.righthalf.filled"
        case .volume:
            "speaker.wave.2.fill"
        case .inputSwitching:
            "cable.connector"
        case .power:
            "powerplug.fill"
        case .ddc:
            "cable.coaxial"
        case .webOS:
            "tv"
        }
    }
}

extension DisplayPopoverView {
    func capabilityBadges(for hardwareDevice: DisplayHardwareDevice?) -> [DisplayCapabilityBadge] {
        DisplayCapabilityBadgePolicy.badges(for: hardwareDevice, titleProvider: badgeTitle(for:))
    }

    func badgeTitle(for capability: DisplayCapability) -> String {
        switch capability {
        case .scaling:
            L10n.string("popover.display.badge.scaling", "Skal.")
        case .brightness:
            L10n.string("popover.display.badge.brightness", "Hell")
        case .volume:
            L10n.string("popover.display.badge.volume", "Ton")
        case .inputSwitching:
            L10n.string("popover.display.badge.input", "Input")
        case .ddc:
            "DDC"
        case .webOS:
            "webOS"
        case .power:
            L10n.string("popover.display.badge.power", "Power")
        case .layout, .refreshRate, .hdr, .contrast:
            capability.title
        }
    }
}
