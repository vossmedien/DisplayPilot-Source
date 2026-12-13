import Foundation

protocol CommercialDefinitiveDenyStoring: Sendable {
    func token() throws -> String?
    func persist(token: String) throws
    func removeToken() throws
}

final class FileCommercialDefinitiveDenyStore: CommercialDefinitiveDenyStoring, @unchecked Sendable {
    private static let maximumTokenBytes = 64 * 1_024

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
            maximumTokenBytes: Self.maximumTokenBytes
        )
    }

    init(
        profile: DistributionProfile = .current,
        resolvedApplicationSupportURL: URL?
    ) {
        self.fileSystem = CommercialDefinitiveDenyFileSystem(
            applicationSupportURL: resolvedApplicationSupportURL,
            bundleIdentifier: profile.bundleIdentifier,
            maximumTokenBytes: Self.maximumTokenBytes
        )
    }

    func token() throws -> String? {
        try lock.withLock { try fileSystem.token() }
    }

    func persist(token: String) throws {
        try lock.withLock { try fileSystem.persist(token: token) }
    }

    func removeToken() throws {
        try lock.withLock { try fileSystem.removeToken() }
    }
}

final class VolatileCommercialDefinitiveDenyStore: CommercialDefinitiveDenyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storedToken: String?

    func token() throws -> String? { lock.withLock { storedToken } }
    func persist(token: String) throws { lock.withLock { storedToken = token } }
    func removeToken() throws { lock.withLock { storedToken = nil } }
}

enum CommercialDefinitiveDenyStoreFactory {
    static func makeDefault(
        profile: DistributionProfile = .current
    ) -> any CommercialDefinitiveDenyStoring {
        if Bundle.main.bundleURL.pathExtension.lowercased() == "app",
           Bundle.main.bundleIdentifier == profile.bundleIdentifier {
            return FileCommercialDefinitiveDenyStore(profile: profile)
        }
        return VolatileCommercialDefinitiveDenyStore()
    }
}

enum CommercialDefinitiveDenyStoreError: Error, Equatable {
    case invalidToken
    case persistenceFailed(Int32)
    case storageUnavailable
    case unsafeStoragePath
}
