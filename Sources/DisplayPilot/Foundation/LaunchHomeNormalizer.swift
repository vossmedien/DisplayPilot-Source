import Darwin
import Foundation

/// Restores `HOME` to the account's directory-services home before any
/// Security/Keychain access. Agent tools (for example Terminal Cockpit/Codex
/// sessions) run with an isolated `HOME` and LaunchServices passes it on to
/// apps they open. The legacy login keychain is resolved through `HOME`, so an
/// inherited foreign `HOME` makes every keychain write fail with
/// `errSecNoDefaultKeychain` and macOS shows "Schlüsselbund nicht gefunden".
enum LaunchHomeNormalizer {
    static func normalizeProcessHome() {
        guard let accountHome = accountHomeDirectory() else { return }
        let current = ProcessInfo.processInfo.environment["HOME"]
        guard let replacement = replacementHome(current: current, accountHome: accountHome) else { return }
        setenv("HOME", replacement, 1)
        DisplayPilotLog.app.notice("Replaced inherited HOME with the account home directory before keychain access.")
    }

    static func replacementHome(current: String?, accountHome: String) -> String? {
        guard !accountHome.isEmpty else { return nil }
        guard let current, !current.isEmpty else { return accountHome }
        let standardizedCurrent = URL(fileURLWithPath: current).standardizedFileURL.path
        let standardizedAccount = URL(fileURLWithPath: accountHome).standardizedFileURL.path
        return standardizedCurrent == standardizedAccount ? nil : accountHome
    }

    private static func accountHomeDirectory() -> String? {
        guard let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir else { return nil }
        return String(cString: directory)
    }
}
