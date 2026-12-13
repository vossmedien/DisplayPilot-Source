import Foundation

protocol CommercialAccessRevalidationMarkerStoring: Sendable {
    func isRequired() throws -> Bool
    func markRequired() throws
    func clearRequired() throws
}

final class FileCommercialAccessRevalidationMarkerStore:
    CommercialAccessRevalidationMarkerStoring,
    @unchecked Sendable
{
    private static let marker = "required-v1"
    private let fileSystem: CommercialDefinitiveDenyFileSystem
    private let lock = NSLock()

    init(
        profile: DistributionProfile = .current,
        fileManager: FileManager = .default
    ) {
        self.fileSystem = CommercialDefinitiveDenyFileSystem(
            applicationSupportURL: fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first,
            bundleIdentifier: profile.bundleIdentifier,
            maximumTokenBytes: 64,
            fileName: "access-revalidation-required-v1.marker",
            temporaryNamePrefix: ".access-revalidation-required-"
        )
    }

    func isRequired() throws -> Bool {
        try lock.withLock {
            guard let value = try fileSystem.token() else { return false }
            guard value == Self.marker else {
                throw CommercialAccessRevalidationMarkerStoreError.invalidMarker
            }
            return true
        }
    }

    func markRequired() throws {
        try lock.withLock { try fileSystem.persist(token: Self.marker) }
    }

    func clearRequired() throws {
        try lock.withLock {
            try fileSystem.removeToken()
            guard try fileSystem.token() == nil else {
                throw CommercialAccessRevalidationMarkerStoreError.clearFailed
            }
        }
    }
}

final class VolatileCommercialAccessRevalidationMarkerStore:
    CommercialAccessRevalidationMarkerStoring,
    @unchecked Sendable
{
    private let lock = NSLock()
    private var required = false

    func isRequired() throws -> Bool { lock.withLock { required } }
    func markRequired() throws { lock.withLock { required = true } }
    func clearRequired() throws { lock.withLock { required = false } }
}

final class UserDefaultsCommercialAccessRevalidationMarkerStore:
    CommercialAccessRevalidationMarkerStoring,
    @unchecked Sendable
{
    private let defaults: UserDefaults
    private let key: String
    private let lock = NSLock()

    init(
        defaults: UserDefaults = .standard,
        profile: DistributionProfile = .current
    ) {
        self.defaults = defaults
        self.key = "\(profile.bundleIdentifier).commercial.access-revalidation-required-v1"
    }

    func isRequired() throws -> Bool {
        try lock.withLock {
            guard let value = defaults.object(forKey: key) else { return false }
            guard let marker = value as? Bool else {
                throw CommercialAccessRevalidationMarkerStoreError.invalidMarker
            }
            return marker
        }
    }

    func markRequired() throws {
        try lock.withLock {
            defaults.set(true, forKey: key)
            guard defaults.synchronize(), defaults.bool(forKey: key) else {
                throw CommercialAccessRevalidationMarkerStoreError.persistenceFailed
            }
        }
    }

    func clearRequired() throws {
        try lock.withLock {
            defaults.removeObject(forKey: key)
            guard defaults.synchronize(), defaults.object(forKey: key) == nil else {
                throw CommercialAccessRevalidationMarkerStoreError.clearFailed
            }
        }
    }
}

final class RedundantCommercialAccessRevalidationMarkerStore:
    CommercialAccessRevalidationMarkerStoring,
    @unchecked Sendable
{
    private let stores: [any CommercialAccessRevalidationMarkerStoring]

    init(stores: [any CommercialAccessRevalidationMarkerStoring]) {
        precondition(!stores.isEmpty)
        self.stores = stores
    }

    func isRequired() throws -> Bool {
        var required = false
        var firstError: (any Error)?
        for store in stores {
            do {
                required = try store.isRequired() || required
            } catch {
                firstError = firstError ?? error
            }
        }
        if required { return true }
        if let firstError { throw firstError }
        return false
    }

    func markRequired() throws {
        var persisted = false
        var firstError: (any Error)?
        for store in stores {
            do {
                try store.markRequired()
                persisted = true
            } catch {
                firstError = firstError ?? error
            }
        }
        if persisted { return }
        throw firstError ?? CommercialAccessRevalidationMarkerStoreError.persistenceFailed
    }

    func clearRequired() throws {
        var firstError: (any Error)?
        for store in stores {
            do {
                try store.clearRequired()
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
        guard try !isRequired() else {
            throw CommercialAccessRevalidationMarkerStoreError.clearFailed
        }
    }
}

enum CommercialAccessRevalidationMarkerStoreFactory {
    static func makeDefault(
        profile: DistributionProfile = .current
    ) -> any CommercialAccessRevalidationMarkerStoring {
        if Bundle.main.bundleURL.pathExtension.lowercased() == "app",
           Bundle.main.bundleIdentifier == profile.bundleIdentifier {
            return RedundantCommercialAccessRevalidationMarkerStore(stores: [
                FileCommercialAccessRevalidationMarkerStore(profile: profile),
                UserDefaultsCommercialAccessRevalidationMarkerStore(profile: profile)
            ])
        }
        return VolatileCommercialAccessRevalidationMarkerStore()
    }
}

enum CommercialAccessRevalidationMarkerStoreError: LocalizedError, Equatable {
    case invalidMarker
    case persistenceFailed
    case clearFailed

    var errorDescription: String? {
        switch self {
        case .invalidMarker:
            return "Die lokale Lizenz-Neuprüfungsmarke ist ungültig."
        case .persistenceFailed:
            return "Die lokale Lizenz-Neuprüfung konnte nicht dauerhaft vorgemerkt werden."
        case .clearFailed:
            return "Die lokale Lizenz-Neuprüfungsmarke konnte nicht entfernt werden."
        }
    }
}
