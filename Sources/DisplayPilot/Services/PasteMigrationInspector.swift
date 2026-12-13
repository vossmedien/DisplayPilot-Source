import AppKit
import Foundation

struct PasteMigrationStatus: Equatable, Sendable {
    var isInstalled: Bool
    var installedVersion: String?
    var isRunning: Bool
}

@MainActor
struct PasteMigrationInspector {
    static let applicationBundleIdentifier = "com.wiheads.paste"
    static let helperBundleIdentifier = "com.wiheads.paste.mac-helper"

    func status() -> PasteMigrationStatus {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.applicationBundleIdentifier)
        let isRunning = !NSRunningApplication.runningApplications(
            withBundleIdentifier: Self.applicationBundleIdentifier
        ).isEmpty || !NSRunningApplication.runningApplications(
            withBundleIdentifier: Self.helperBundleIdentifier
        ).isEmpty
        return PasteMigrationStatus(
            isInstalled: url != nil,
            installedVersion: url.flatMap(Self.version(at:)),
            isRunning: isRunning
        )
    }

    func openPaste() {
        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: Self.applicationBundleIdentifier
        ) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    static func version(at applicationURL: URL) -> String? {
        guard let bundle = Bundle(url: applicationURL) else { return nil }
        return bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }
}
