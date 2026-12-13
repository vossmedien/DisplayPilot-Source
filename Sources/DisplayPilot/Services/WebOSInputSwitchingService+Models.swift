import Foundation

enum WebOSManifest {
    static let requiredPermissions = [
        "LAUNCH",
        "LAUNCH_WEBAPP",
        "APP_TO_APP",
        "CONTROL_INPUT_MEDIA_PLAYBACK",
        "CONTROL_POWER",
        "CONTROL_AUDIO",
        "CONTROL_INPUT",
        "READ_INSTALLED_APPS",
        "READ_INPUT_DEVICE_LIST",
        "READ_RUNNING_APPS",
        "READ_TV_CURRENT_TIME",
        "CONTROL_DISPLAY"
    ]

    static func make() -> [String: Any] {
        [
            "manifestVersion": 1,
            "appVersion": "0.1.0",
            "signed": [
                "created": "20260612",
                "appId": "de.vossmedien.DisplayPilot",
                "vendorId": "vossmedien"
            ],
            "permissions": requiredPermissions
        ]
    }
}

struct WebOSInputSwitchPlan: Equatable, Sendable {
    let inputID: String
    let inputTitle: String
    let launchAppID: String?

    init(inputID: String) {
        self.inputID = inputID
        self.inputTitle = inputID.replacingOccurrences(of: "_", with: " ")
        self.launchAppID = Self.inputAppID(for: inputID)
    }

    var switchedMessage: String {
        "Input \(inputTitle) gesendet."
    }

    var launchedMessage: String {
        "Input \(inputTitle) per HDMI-App gestartet."
    }

    private static func inputAppID(for inputID: String) -> String? {
        switch inputID {
        case "HDMI_1":
            return "com.webos.app.hdmi1"
        case "HDMI_2":
            return "com.webos.app.hdmi2"
        case "HDMI_3":
            return "com.webos.app.hdmi3"
        case "HDMI_4":
            return "com.webos.app.hdmi4"
        default:
            return nil
        }
    }
}
