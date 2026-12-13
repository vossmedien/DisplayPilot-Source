import Foundation

/// Tests must never address the login keychain.
///
/// A headless test process without an unlocked keychain makes macOS post an
/// authentication dialog; when nobody answers it, the test keeps the keychain
/// call open and the process can stay alive for hours. Every keychain-backed
/// store therefore refuses to run inside a test process and points to the
/// in-memory test doubles instead.
///
/// The detection requires *both* the XCTest framework and a test harness marker
/// (the harness environment variables or an `.xctest` main bundle), so the lock
/// can never engage in the shipped app.
enum KeychainAccessPolicy {
    static var isRunningInTestProcess: Bool {
        guard NSClassFromString("XCTestCase") != nil else { return false }
        let environment = ProcessInfo.processInfo.environment
        if environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil {
            return true
        }
        if Bundle.main.bundleURL.pathExtension.lowercased() == "xctest" {
            return true
        }
        if Bundle.main.bundleURL.path.contains(".xctest/") {
            return true
        }
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasSuffix(".xctest") }) {
            return true
        }
        return Bundle.allBundles.contains {
            $0.bundleURL.pathExtension.lowercased() == "xctest"
        }
    }

    static func checkAccess() throws {
        if isRunningInTestProcess {
            throw KeychainAccessPolicyError.blockedInTestProcess
        }
    }
}

enum KeychainAccessPolicyError: LocalizedError, Equatable {
    case blockedInTestProcess

    var errorDescription: String? {
        "Der Anmeldeschlüsselbund ist in Testprozessen gesperrt. Verwende einen In-Memory-Testdouble."
    }
}
