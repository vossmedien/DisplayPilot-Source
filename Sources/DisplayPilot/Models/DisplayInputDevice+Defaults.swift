import Foundation

extension DisplayInputDevice {
    static func ddcDevice(for display: DimmableDisplay) -> DisplayInputDevice {
        if DisplayIdentity.knownIdentity(for: display) == .ultrawide {
            return ultrawideDDC.connected(to: display)
        }

        let identity = DisplayIdentity.identity(for: display)

        return DisplayInputDevice(
            id: "ddc-\(identity.id.lowercased())",
            display: identity,
            backend: .ddcCI,
            sources: genericDDCSources(prefix: "ddc-\(identity.id.lowercased())"),
            runtimeDisplayID: display.id
        )
    }

    static let lgWebOS = DisplayInputDevice(
        id: "lg-webos",
        display: .lg,
        backend: .webOS,
        sources: [
            DisplayInputSource(id: "lg-hdmi-1", title: "HDMI 1", value: "HDMI_1", systemImage: "1.circle"),
            DisplayInputSource(id: "lg-hdmi-2", title: "HDMI 2", value: "HDMI_2", systemImage: "2.circle"),
            DisplayInputSource(id: "lg-hdmi-3", title: "HDMI 3", value: "HDMI_3", systemImage: "3.circle"),
            DisplayInputSource(id: "lg-hdmi-4", title: "HDMI 4", value: "HDMI_4", systemImage: "4.circle")
        ]
    )

    static let ultrawideDDC = DisplayInputDevice(
        id: "ultrawide-ddc",
        display: .ultrawide,
        backend: .ddcCI,
        sources: [
            DisplayInputSource(id: "ultrawide-dp-1", title: "DP", value: "0x0F", systemImage: "displayport"),
            DisplayInputSource(id: "ultrawide-hdmi-1", title: "HDMI 1", value: "0x11", systemImage: "1.circle"),
            DisplayInputSource(id: "ultrawide-hdmi-2", title: "HDMI 2", value: "0x12", systemImage: "2.circle")
        ]
    )

    static let defaults: [DisplayInputDevice] = [.lgWebOS, .ultrawideDDC]

    private static func genericDDCSources(prefix: String) -> [DisplayInputSource] {
        [
            DisplayInputSource(id: "\(prefix)-dp-1", title: "DisplayPort 1", value: "0x0F", systemImage: "displayport"),
            DisplayInputSource(id: "\(prefix)-dp-2", title: "DisplayPort 2", value: "0x10", systemImage: "displayport"),
            DisplayInputSource(id: "\(prefix)-hdmi-1", title: "HDMI 1", value: "0x11", systemImage: "1.circle"),
            DisplayInputSource(id: "\(prefix)-hdmi-2", title: "HDMI 2", value: "0x12", systemImage: "2.circle"),
            DisplayInputSource(id: "\(prefix)-hdmi-3", title: "HDMI 3", value: "0x13", systemImage: "3.circle"),
            DisplayInputSource(id: "\(prefix)-hdmi-4", title: "HDMI 4", value: "0x14", systemImage: "4.circle"),
            DisplayInputSource(id: "\(prefix)-usb-c", title: "USB-C", value: "0x1B", systemImage: "cable.connector")
        ]
    }
}
