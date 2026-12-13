import Foundation

@MainActor
final class ClipboardRepositoryProvider {
    typealias RepositoryFactory = @MainActor (ClipboardStorageLocations) -> SQLiteClipboardRepository

    private let locationsFactory: @MainActor () throws -> ClipboardStorageLocations
    private let repositoryFactory: RepositoryFactory
    private var cachedRepository: SQLiteClipboardRepository?
    private var isSessionSecuritySuspended = false
    private var sessionSecurityCleanupStarted = false
    private var sessionSecurityPurgeStarted = false

    init(
        locationsFactory: @escaping @MainActor () throws -> ClipboardStorageLocations = {
            try ClipboardStorageLocations.applicationSupport()
        },
        repositoryFactory: @escaping RepositoryFactory = { locations in
            SQLiteClipboardRepository(
                locations: locations,
                crypto: ClipboardCryptoService()
            )
        }
    ) {
        self.locationsFactory = locationsFactory
        self.repositoryFactory = repositoryFactory
    }

    func repository() throws -> any ClipboardRepositoryAccess {
        guard !isSessionSecuritySuspended else { throw ClipboardDatabaseError.notPrepared }
        if let cachedRepository { return cachedRepository }
        let repository = repositoryFactory(try locationsFactory())
        cachedRepository = repository
        return repository
    }

    func release() {
        cachedRepository = nil
    }

    func clearSensitiveCache() async {
        guard let cachedRepository else { return }
        await cachedRepository.clearSensitiveCache()
    }

    var hasCachedRepository: Bool { cachedRepository != nil }

    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
    }

    func suspendForSessionSecurity() async {
        beginSessionSecuritySuspension()
        guard !sessionSecurityCleanupStarted else { return }
        sessionSecurityCleanupStarted = true
        await cachedRepository?.clearSensitiveCache()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        guard !sessionSecurityPurgeStarted else { return }
        sessionSecurityPurgeStarted = true
        await cachedRepository?.clearSensitiveCache()
        cachedRepository = nil
    }

    func resumeAfterSessionSecurity() async {
        guard isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = false
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
    }
}
