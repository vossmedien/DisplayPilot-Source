import Foundation

protocol CommercialEligibleReleaseDownloading: Sendable {
    func download(
        authorization: CommercialUpdateAuthorization,
        sparkleSignature: String,
        sparklePublicKey: String,
        fileManager: FileManager
    ) async throws -> CommercialEligibleReleaseStagedArtifact
}

final class CommercialEligibleReleaseStagedArtifact: @unchecked Sendable {
    private let lock = NSLock()
    private let destination: URL
    private let fileManager: FileManager
    private var staging: URL?

    init(staging: URL, destination: URL, fileManager: FileManager) {
        self.staging = staging
        self.destination = destination
        self.fileManager = fileManager
    }

    deinit {
        discard()
    }

    @MainActor
    func persist() throws -> URL {
        try lock.withLock {
            guard let staging else {
                throw CommercialEligibleReleaseDownloadError.destinationUnavailable
            }
            do {
                try fileManager.moveItem(at: staging, to: destination)
                self.staging = nil
                return destination
            } catch {
                throw CommercialEligibleReleaseDownloadError.destinationUnavailable
            }
        }
    }

    func discard() {
        lock.withLock {
            guard let staging else { return }
            try? fileManager.removeItem(at: staging)
            self.staging = nil
        }
    }
}
