import AppKit
import Foundation

@MainActor
protocol PermissionSettingsOpening {
    func openSettings(for permission: PermissionKind)
}

struct SystemPermissionSettingsOpener: PermissionSettingsOpening {
    func openSettings(for permission: PermissionKind) {
        switch permission {
        case .accessibility:
            SystemSettingsService.openPrivacySettings(.accessibility)
        case .inputMonitoring:
            SystemSettingsService.openPrivacySettings(.inputMonitoring)
        case .screenRecording:
            SystemSettingsService.openPrivacySettings(.screenRecording)
        case .microphone:
            SystemSettingsService.openPrivacySettings(.microphone)
        case .camera:
            SystemSettingsService.openPrivacySettings(.camera)
        case .speechRecognition:
            SystemSettingsService.openPrivacySettings(.speechRecognition)
        case .loginItems:
            SystemSettingsService.openLoginItemsSettings()
        case .localNetwork:
            SystemSettingsService.openPrivacySettings(.localNetwork)
        }
    }
}

enum SystemSettingsService {
    enum PrivacyPane {
        case accessibility
        case inputMonitoring
        case screenRecording
        case microphone
        case camera
        case speechRecognition
        case localNetwork

        var candidateURLs: [String] {
            switch self {
            case .accessibility:
                [
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
                ]
            case .inputMonitoring:
                [
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent",
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent"
                ]
            case .screenRecording:
                [
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
                ]
            case .microphone:
                [
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone",
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Microphone"
                ]
            case .camera:
                [
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera",
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Camera"
                ]
            case .speechRecognition:
                [
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition",
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_SpeechRecognition"
                ]
            case .localNetwork:
                [
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?privacy-localnetwork",
                    "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocalNetwork",
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork"
                ]
            }
        }
    }

    @MainActor
    static func openDisplaySettings() {
        DisplayPilotLog.settings.info("Opening macOS Display settings")
        _ = openSystemSettingsApp()
        openDisplaySettingsURLSoon()
    }

    @MainActor
    static func openPrivacySettings(_ pane: PrivacyPane) {
        openFirstAvailableURL(pane.candidateURLs)
    }

    @MainActor
    static func openLoginItemsSettings() {
        openFirstAvailableURL([
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.users?LoginItems"
        ])
    }

    @MainActor
    @discardableResult
    private static func openFirstAvailableURL(_ candidateURLs: [String]) -> Bool {
        let urls = candidateURLs.compactMap(URL.init(string:))
        return openFirstAvailableURL(urls, preferredApplicationURL: systemSettingsApplicationURL())
    }

    @MainActor
    @discardableResult
    private static func openFirstAvailableURL(
        _ urls: [URL],
        preferredApplicationURL: URL?
    ) -> Bool {
        guard let url = urls.first else {
            return openSystemSettingsApp()
        }

        if let preferredApplicationURL {
            let configuration = activatingOpenConfiguration()
            NSWorkspace.shared.open([url], withApplicationAt: preferredApplicationURL, configuration: configuration) { runningApp, error in
                if error != nil, urls.count > 1 {
                    Task { @MainActor in
                        _ = openFirstAvailableURL(Array(urls.dropFirst()), preferredApplicationURL: preferredApplicationURL)
                    }
                    return
                }

                runningApp?.activate(options: [.activateAllWindows])
            }
            return true
        }

        if NSWorkspace.shared.open(url) {
            activateSystemSettingsSoon()
            return true
        }

        return openFirstAvailableURL(Array(urls.dropFirst()), preferredApplicationURL: nil)
    }

    @MainActor
    @discardableResult
    private static func openSystemSettingsApp() -> Bool {
        guard let url = systemSettingsApplicationURL() else {
            openSystemSettingsWithOpenTool()
            return false
        }

        let configuration = activatingOpenConfiguration()
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { runningApp, _ in
            DisplayPilotLog.settings.info("System Settings openApplication callback appAvailable=\(runningApp != nil, privacy: .public)")
            runningApp?.activate(options: [.activateAllWindows])
        }
        activateSystemSettingsSoon()
        return true
    }

    private static func systemSettingsApplicationURL() -> URL? {
        let candidatePaths = [
            "/System/Applications/System Settings.app",
            "/System/Applications/System Preferences.app"
        ]

        for path in candidatePaths {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                continue
            }

            return url
        }

        return nil
    }

    private static func activatingOpenConfiguration() -> NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        return configuration
    }

    private static func openDisplaySettingsURLSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            let candidateURLs = [
                "x-apple.systempreferences:com.apple.Displays-Settings.extension",
                "x-apple.systempreferences:com.apple.preference.displays?Arrangement",
                "x-apple.systempreferences:com.apple.preference.displays"
            ]
            let didOpen = openFirstAvailableURL(candidateURLs)
            DisplayPilotLog.settings.info("Display settings deep link requested didOpen=\(didOpen, privacy: .public)")
            activateSystemSettingsSoon()
        }
    }

    private static func activateSystemSettingsSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let runningApp = NSRunningApplication
                .runningApplications(withBundleIdentifier: "com.apple.systempreferences")
                .first ?? NSWorkspace.shared.runningApplications.first { app in
                    app.bundleIdentifier == "com.apple.systempreferences" ||
                    app.localizedName == "System Settings" ||
                    app.localizedName == "System Preferences"
                }

            guard let runningApp else {
                DisplayPilotLog.settings.info("System Settings is not running after NSWorkspace open; using open tool fallback")
                openSystemSettingsWithOpenTool()
                return
            }

            DisplayPilotLog.settings.info("Activating System Settings")
            runningApp.activate(options: [.activateAllWindows])
        }
    }

    private static func openSystemSettingsWithOpenTool() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", "System Settings"]

        do {
            try process.run()
            DisplayPilotLog.settings.info("System Settings open tool fallback launched")
        } catch {
            let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DisplayPilotLog.settings.error("System Settings open tool fallback failed: \(redactedError, privacy: .public)")
        }
    }
}
