import CryptoKit
import Foundation
import RecorderCore

enum CommercialEligibleReleaseDownloadError: LocalizedError, Equatable, Sendable {
    case unavailable
    case invalidResponse
    case invalidArtifact
    case invalidSparkleSignature
    case destinationUnavailable

    var errorDescription: String? {
        switch self {
        case .unavailable:
            L10n.string(
                "commercial.updates.lastEligibleUnavailable",
                "Für diese Lizenz ist derzeit keine ältere berechtigte Version abrufbar."
            )
        case .invalidResponse:
            L10n.string(
                "commercial.updates.lastEligibleInvalidResponse",
                "Der Download der letzten berechtigten Version lieferte keine gültige Antwort."
            )
        case .invalidArtifact:
            L10n.string(
                "commercial.updates.lastEligibleInvalidArtifact",
                "Größe oder Prüfsumme der geladenen Version stimmt nicht mit der signierten Freigabe überein."
            )
        case .invalidSparkleSignature:
            L10n.string(
                "commercial.updates.lastEligibleInvalidSignature",
                "Die Sparkle-Signatur der geladenen Version ist ungültig."
            )
        case .destinationUnavailable:
            L10n.string(
                "commercial.updates.lastEligibleDestination",
                "Die berechtigte Version konnte nicht sicher im Downloads-Ordner abgelegt werden."
            )
        }
    }
}

struct CommercialEligibleReleaseDownloader: CommercialEligibleReleaseDownloading, Sendable {
    func download(
        authorization: CommercialUpdateAuthorization,
        sparkleSignature: String,
        sparklePublicKey: String,
        fileManager: FileManager = .default
    ) async throws -> CommercialEligibleReleaseStagedArtifact {
        guard let signature = Data(base64Encoded: sparkleSignature), signature.count == 64,
              let publicKeyData = Data(base64Encoded: sparklePublicKey), publicKeyData.count == 32,
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
        else { throw CommercialEligibleReleaseDownloadError.invalidSparkleSignature }

        var request = URLRequest(url: authorization.downloadURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 300
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("Bearer \(authorization.bearerToken)", forHTTPHeaderField: "Authorization")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        let session = URLSession(
            configuration: configuration,
            delegate: CommercialDownloadRedirectRejectingDelegate(),
            delegateQueue: nil
        )
        defer { session.invalidateAndCancel() }

        let (temporaryURL, response) = try await withTaskCancellationHandler {
            try await session.download(for: request)
        } onCancel: {
            session.invalidateAndCancel()
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              http.url == authorization.downloadURL
        else { throw CommercialEligibleReleaseDownloadError.invalidResponse }
        let values = try temporaryURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true,
              values.isSymbolicLink != true,
              values.fileSize == authorization.artifactSizeBytes,
              try FileSHA256.hexadecimalDigest(
                of: temporaryURL,
                cancellationCheck: { try Task.checkCancellation() }
              ) == authorization.artifactSHA256
        else { throw CommercialEligibleReleaseDownloadError.invalidArtifact }
        let artifact = try Data(contentsOf: temporaryURL, options: [.mappedIfSafe])
        guard publicKey.isValidSignature(signature, for: artifact) else {
            throw CommercialEligibleReleaseDownloadError.invalidSparkleSignature
        }

        guard let downloadsDirectory = fileManager.urls(
            for: .downloadsDirectory,
            in: .userDomainMask
        ).first else { throw CommercialEligibleReleaseDownloadError.destinationUnavailable }
        let fileName = authorization.downloadURL.lastPathComponent
        guard fileName.range(
            of: #"^[A-Za-z0-9][A-Za-z0-9._-]*\.zip$"#,
            options: .regularExpression
        ) != nil else { throw CommercialEligibleReleaseDownloadError.destinationUnavailable }
        try fileManager.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        let destination = uniqueDestination(
            directory: downloadsDirectory,
            fileName: fileName,
            fileManager: fileManager
        )
        let staging = downloadsDirectory.appendingPathComponent(
            ".displaypilot-\(UUID().uuidString.lowercased()).partial",
            isDirectory: false
        )
        var transfersStagingOwnership = false
        defer {
            if !transfersStagingOwnership, fileManager.fileExists(atPath: staging.path) {
                try? fileManager.removeItem(at: staging)
            }
        }
        do {
            try fileManager.copyItem(at: temporaryURL, to: staging)
            let stagedValues = try staging.resourceValues(forKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey
            ])
            guard stagedValues.isRegularFile == true,
                  stagedValues.isSymbolicLink != true,
                  stagedValues.fileSize == authorization.artifactSizeBytes,
                  try FileSHA256.hexadecimalDigest(
                    of: staging,
                    cancellationCheck: { try Task.checkCancellation() }
                  ) == authorization.artifactSHA256
            else { throw CommercialEligibleReleaseDownloadError.invalidArtifact }
            try Task.checkCancellation()
        } catch let error as CommercialEligibleReleaseDownloadError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw CommercialEligibleReleaseDownloadError.destinationUnavailable
        }
        transfersStagingOwnership = true
        return CommercialEligibleReleaseStagedArtifact(
            staging: staging,
            destination: destination,
            fileManager: fileManager
        )
    }

    private func uniqueDestination(
        directory: URL,
        fileName: String,
        fileManager: FileManager
    ) -> URL {
        let requested = directory.appendingPathComponent(fileName, isDirectory: false)
        guard fileManager.fileExists(atPath: requested.path) else { return requested }
        let base = requested.deletingPathExtension().lastPathComponent
        let pathExtension = requested.pathExtension
        for suffix in 2...10_000 {
            let candidate = directory
                .appendingPathComponent("\(base)-\(suffix)", isDirectory: false)
                .appendingPathExtension(pathExtension)
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
        }
        return directory
            .appendingPathComponent("\(base)-\(UUID().uuidString.lowercased())", isDirectory: false)
            .appendingPathExtension(pathExtension)
    }
}

private final class CommercialDownloadRedirectRejectingDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
