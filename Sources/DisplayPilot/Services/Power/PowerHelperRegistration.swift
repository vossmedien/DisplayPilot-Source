import DisplayPilotPowerIPC
import Foundation
import ServiceManagement

enum PowerHelperAvailability: Equatable, Sendable {
    case notPackaged, notRegistered, requiresApproval, enabled
}

actor PowerHelperRegistration: PowerHelperRegistering {
    func availability() -> PowerHelperAvailability {
        guard let service else { return .notPackaged }
        switch service.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered: return .notRegistered
        // The bundle was checked above. A failed system-service lookup still
        // needs an explicit registration attempt, which reports its real error.
        case .notFound: return .notRegistered
        @unknown default: return .notPackaged
        }
    }

    /// Called only by the explicit installation button, never by app start or a scene restore.
    func register() throws -> PowerHelperAvailability {
        guard let service else { throw PowerHelperFailure.helperUnavailable }
        if service.status == .notRegistered || service.status == .notFound {
            do { try service.register() }
            catch {
                // macOS can return an error while correctly waiting for the
                // administrator's approval. Keep that actionable state visible.
                guard service.status == .requiresApproval else { throw error }
            }
        }
        return availability()
    }

    func unregister(afterStopping client: any PowerHelperMessaging) async throws -> PowerHelperAvailability {
        guard let service else { throw PowerHelperFailure.helperUnavailable }
        // A previously revoked daemon cannot prove that its persistent recovery journal is clear.
        guard service.status != .requiresApproval else { throw PowerHelperFailure.restorationPending }
        if service.status == .enabled {
            let result = try await client.send(.init(command: .prepareForRemoval))
            guard result.state == .idle else { throw PowerHelperFailure.restorationPending }
        }
        // A helper with unresolved restoration is kept registered so its watchdog/relaunch can recover.
        await client.disconnect()
        try await service.unregister()
        return availability()
    }

    private var service: SMAppService? {
        guard let identifier = Bundle.main.bundleIdentifier, PowerHelperIdentity.appIdentifiers.contains(identifier) else { return nil }
        let name = identifier + PowerHelperIdentity.helperSuffix + ".plist"
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LaunchDaemons/" + name)
        let executable = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/HelperTools/DisplayPilotPowerHelper")
        guard FileManager.default.fileExists(atPath: url.path),
              FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
        return SMAppService.daemon(plistName: name)
    }
}
