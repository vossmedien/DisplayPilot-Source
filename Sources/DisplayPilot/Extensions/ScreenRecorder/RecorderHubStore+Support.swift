import AppKit
import CryptoKit
import Foundation
import LicenseCore
import RecorderCore
import RecorderHub
import Security
import UniformTypeIdentifiers


@MainActor
extension RecorderHubStore {
    func parsedEndpoint() throws -> HubEndpoint {
        let trimmed = endpointText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else { throw HubEndpointError.notAbsolute }
        return try HubEndpoint(url)
    }

    func makeClient(endpoint: HubEndpoint) -> HubAPIClient {
        HubAPIClient(
            endpoint: endpoint,
            transport: URLSessionHubTransport(),
            secretStore: secretStore
        )
    }

    func makeUploader(endpoint: HubEndpoint) throws -> TusUploader {
        TusUploader(
            endpoint: endpoint,
            transport: URLSessionHubTransport(),
            secretStore: secretStore,
            checkpointStore: try makeCheckpointStore(endpoint: endpoint)
        )
    }

    func makeCheckpointStore(endpoint: HubEndpoint) throws -> FileTusCheckpointStore {
        FileTusCheckpointStore(directoryURL: try checkpointDirectory(endpoint: endpoint))
    }

    func checkpointDirectory(endpoint: HubEndpoint) throws -> URL {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw RecorderWorkspaceError.projectLocationUnavailable
        }
        return support
            .appendingPathComponent("DisplayPilot", isDirectory: true)
            .appendingPathComponent("Recorder", isDirectory: true)
            .appendingPathComponent("HubUploads", isDirectory: true)
            .appendingPathComponent(endpoint.identifier, isDirectory: true)
    }

    func transferID(endpoint: HubEndpoint, fileURL: URL) async throws -> UUID {
        let identity: TusUploadSourceIdentity
        do {
            identity = try await LocalTusFileSource().identity(for: fileURL)
        } catch {
            throw TusUploadError.invalidSource
        }
        guard identity.standardizedFileURL.pathExtension.lowercased() == "dpvideo" else {
            throw TusUploadError.invalidSource
        }
        let pathDigest = SHA256.hash(data: Data(identity.standardizedFileURL.path.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return StableUUID.derived(
            from: Self.transferNamespace,
            discriminator: [
                endpoint.identifier,
                pathDigest,
                String(identity.size),
                String(identity.modificationTimeNanoseconds),
                identity.fileNumber.map(String.init) ?? "none"
            ].joined(separator: ":")
        )
    }

    func markSelectedPackageUnusableIfNeeded(_ error: Error) {
        guard let uploadError = error as? TusUploadError else { return }
        switch uploadError {
        case .invalidSource, .sourceChanged:
            selectedPackageIsUsable = false
        default:
            break
        }
    }

    func restoreUploadCheckpointIfNeeded(endpoint: HubEndpoint) async {
        guard restoredCheckpointEndpointID != endpoint.identifier,
              checkpointRestoreInProgressEndpointID != endpoint.identifier,
              !uploadState.isActive
        else { return }
        checkpointRestoreInProgressEndpointID = endpoint.identifier
        defer {
            if checkpointRestoreInProgressEndpointID == endpoint.identifier {
                checkpointRestoreInProgressEndpointID = nil
            }
        }

        do {
            let store = try makeCheckpointStore(endpoint: endpoint)
            let inventory = try await store.inventory(for: endpoint)
            guard (try? parsedEndpoint())?.identifier == endpoint.identifier else { return }
            restoredCheckpointEndpointID = endpoint.identifier
            if inventory.invalidEntryCount > 0 || inventory.checkpoints.count > 1 {
                uploadRecoveryWarning = L10n.format(
                    "recorder.hub.upload.inventoryWarning",
                    "%d fortsetzbare Uploads und %d ungültige Checkpoint-Dateien gefunden. Der zuletzt aktualisierte gültige Upload wird angezeigt; die übrigen Dateien bleiben unverändert.",
                    inventory.checkpoints.count,
                    inventory.invalidEntryCount
                )
            } else {
                uploadRecoveryWarning = nil
            }

            guard selectedPackageURL == nil,
                  activeTransferID == nil,
                  let checkpoint = inventory.checkpoints.first
            else { return }

            let currentIdentity = try? await LocalTusFileSource().identity(
                for: checkpoint.source.standardizedFileURL
            )
            let sourceMatches = currentIdentity == checkpoint.source
            selectedPackageURL = checkpoint.source.standardizedFileURL
            selectedPackageIsUsable = sourceMatches
            uploadProgress = TusUploadProgress(
                transferID: checkpoint.transferID,
                bytesUploaded: checkpoint.uploadOffset,
                totalBytes: checkpoint.uploadLength
            )

            if checkpoint.remoteState == .completed {
                try await store.remove(transferID: checkpoint.transferID)
                hasRetainedCheckpoint = false
                uploadState = .completed(videoID: checkpoint.completedVideoID)
                return
            }

            activeTransferID = checkpoint.transferID
            activeTransferEndpoint = endpoint
            hasRetainedCheckpoint = true
            guard sourceMatches else {
                uploadState = .failed(L10n.string(
                    "recorder.hub.upload.recoveredSourceUnavailable",
                    "Der unterbrochene Upload wurde gefunden, aber das lokale .dpvideo fehlt oder wurde verändert. Lösche den Teilupload bewusst, bevor du ein anderes Paket auswählst."
                ))
                return
            }
            switch checkpoint.remoteState {
            case .uploading, .validating:
                uploadState = .paused
            case .failed, .terminated:
                selectedPackageIsUsable = false
                uploadState = .failed(L10n.string(
                    "recorder.hub.upload.recoveredTerminal",
                    "Der gespeicherte Teilupload ist auf dem Hub bereits fehlgeschlagen oder beendet. Lösche seinen lokalen und remoten Rest bewusst."
                ))
            case .completed:
                break
            }
        } catch {
            uploadRecoveryWarning = Self.safeMessage(error)
        }
    }

    func deviceIdentifier() -> UUID {
        if let value = defaults.string(forKey: Self.deviceIDDefaultsKey),
           let existing = UUID(uuidString: value) {
            return existing
        }
        let created = UUID()
        defaults.set(created.uuidString.lowercased(), forKey: Self.deviceIDDefaultsKey)
        return created
    }

    /// Pairing without a stored continuity token must use a new identifier.
    /// The Hub deliberately refuses an existing device identifier without its
    /// previous token, and any old upload checkpoints belong to that previous
    /// server-side device owner.
    func deviceIdentifierForPairing(endpoint: HubEndpoint) async throws -> UUID {
        if try await secretStore.loadDeviceCredential(endpointID: endpoint.identifier) != nil {
            return deviceIdentifier()
        }

        let hadRetainedCheckpoint = hasRetainedCheckpoint
        let discardedCount = try await discardLocalUploadCheckpoints(endpoint: endpoint)
        let control = uploadControl
        let task = uploadTask
        activeUploadAttemptID = nil
        await control?.cancel()
        task?.cancel()
        uploadControl = nil
        uploadTask = nil
        activeTransferID = nil
        activeTransferEndpoint = nil
        hasRetainedCheckpoint = false
        uploadProgress = nil
        restoredCheckpointEndpointID = endpoint.identifier
        checkpointRestoreInProgressEndpointID = nil
        uploadState = selectedPackageURL == nil ? .idle : .selected
        defaults.removeObject(forKey: Self.deviceIDDefaultsKey)

        if hadRetainedCheckpoint || discardedCount > 0 {
            uploadRecoveryWarning = L10n.string(
                "recorder.hub.upload.discardedWithoutCredential",
                "Nicht mehr autorisierbare lokale Upload-Checkpoints wurden verworfen. Serverseitige Teiluploads laufen automatisch ab; das lokale .dpvideo bleibt erhalten."
            )
        } else {
            uploadRecoveryWarning = nil
        }
        return deviceIdentifier()
    }

    func discardLocalUploadCheckpoints(endpoint: HubEndpoint) async throws -> Int {
        let store = try makeCheckpointStore(endpoint: endpoint)
        let inventory = try await store.inventory(for: endpoint)
        for checkpoint in inventory.checkpoints {
            try await store.remove(transferID: checkpoint.transferID)
        }
        return inventory.checkpoints.count
    }

    @discardableResult
    func handleDeviceAuthorizationFailure(_ error: Error, endpoint: HubEndpoint) async -> Bool {
        let statusCode: Int?
        if let uploadError = error as? TusUploadError,
           case .server(let server) = uploadError {
            statusCode = server.statusCode
        } else if let clientError = error as? HubClientError,
                  case .server(let server) = clientError {
            statusCode = server.statusCode
        } else {
            statusCode = nil
        }
        guard statusCode == 401 else { return false }

        let control = uploadControl
        let task = uploadTask
        activeUploadAttemptID = nil
        await control?.cancel()
        task?.cancel()
        let hadRetainedCheckpoint = hasRetainedCheckpoint
        do {
            let discardedCount = try await discardLocalUploadCheckpoints(endpoint: endpoint)
            // HubRequestExecutor already attempts this removal on a device
            // 401. Repeat it here and require success before rotating the
            // identifier so a Keychain failure cannot poison the next pair.
            try await secretStore.removeDeviceCredential(endpointID: endpoint.identifier)
            defaults.removeObject(forKey: Self.deviceIDDefaultsKey)
            uploadControl = nil
            uploadTask = nil
            activeTransferID = nil
            activeTransferEndpoint = nil
            hasRetainedCheckpoint = false
            uploadProgress = nil
            restoredCheckpointEndpointID = endpoint.identifier
            checkpointRestoreInProgressEndpointID = nil
            uploadState = selectedPackageURL == nil ? .idle : .selected

            let discardedUpload = hadRetainedCheckpoint || discardedCount > 0
            let message = discardedUpload
                ? L10n.string(
                    "recorder.hub.deviceRevoked.uploadDiscarded",
                    "Der Hub hat das Gerätetoken widerrufen. Die lokale Kopplung und nicht mehr fortsetzbare Upload-Checkpoints wurden entfernt; serverseitige Teiluploads laufen automatisch ab. Kopple diesen Mac mit einem neuen Einmalcode erneut."
                )
                : L10n.string(
                    "recorder.hub.deviceRevoked",
                    "Der Hub hat das Gerätetoken abgelehnt oder widerrufen. Die lokale Kopplung wurde entfernt; kopple diesen Mac mit einem neuen Einmalcode erneut."
                )
            uploadRecoveryWarning = discardedUpload ? message : nil
            connectionState = .pairingRequired(message)
        } catch {
            let message = L10n.format(
                "recorder.hub.deviceRevoked.cleanupFailed",
                "Der Hub hat das Gerätetoken widerrufen, aber die lokale Kopplung konnte noch nicht vollständig bereinigt werden: %@. Prüfe die Verbindung erneut; eine Neukopplung bleibt bis zur sicheren Bereinigung gesperrt.",
                Self.safeMessage(error)
            )
            uploadRecoveryWarning = message
            connectionState = .failed(message)
            uploadState = .failed(message)
        }
        return true
    }

    static func safeMessage(_ error: Error) -> String {
        let message: String
        if let endpointError = error as? HubEndpointError {
            message = switch endpointError {
            case .notAbsolute:
                L10n.string("recorder.hub.error.endpoint", "Gib eine vollständige Hub-URL ein.")
            case .insecureRemoteEndpoint:
                L10n.string("recorder.hub.error.https", "Für entfernte Hubs ist HTTPS erforderlich; HTTP ist nur für Loopback erlaubt.")
            case .credentialsNotAllowed, .queryOrFragmentNotAllowed, .pathNotAllowed, .invalidPort:
                L10n.string("recorder.hub.error.origin", "Die Hub-URL muss ausschließlich aus einem gültigen Origin ohne Zugangsdaten, Pfad, Query oder Fragment bestehen.")
            case .foreignURL, .invalidUploadLocation:
                L10n.string("recorder.hub.error.foreignURL", "Der Hub hat eine nicht vertrauenswürdige oder fremde URL geliefert.")
            }
        } else if let clientError = error as? HubClientError {
            message = hubClientMessage(clientError)
        } else if let uploadError = error as? TusUploadError {
            message = tusMessage(uploadError)
        } else {
            message = error.localizedDescription
        }
        return PrivacyRedactor.redactSensitiveText(message)
    }

    static func hubClientMessage(_ error: HubClientError) -> String {
        switch error {
        case .secret(.credentialMissing):
            L10n.string("recorder.hub.error.notPaired", "Für diesen Hub fehlt eine gültige lokale Kopplung.")
        case .secret:
            L10n.string("recorder.hub.error.secret", "Die sichere Hub-Kopplung ist ungültig oder nicht verfügbar.")
        case .server(let server):
            serverMessage(server)
        case .transport(.cancelled):
            L10n.string("recorder.hub.error.cancelled", "Die Hub-Anfrage wurde abgebrochen.")
        case .transport(.timeout):
            L10n.string("recorder.hub.error.timeout", "Der Hub hat nicht rechtzeitig geantwortet.")
        case .transport(.tlsFailure):
            L10n.string("recorder.hub.error.tls", "Die sichere TLS-Verbindung zum Hub ist fehlgeschlagen.")
        case .transport:
            L10n.string("recorder.hub.error.network", "Der Hub ist über das Netzwerk derzeit nicht erreichbar.")
        case .invalidResponse:
            L10n.string("recorder.hub.error.response", "Der Hub hat eine ungültige oder zu große Antwort geliefert.")
        case .invalidETag:
            L10n.string("recorder.hub.error.etag", "Die Hub-Revision konnte nicht sicher bestätigt werden.")
        case .invalidModel:
            L10n.string("recorder.hub.error.request", "Die Hub-Anfrage enthält ungültige oder unvollständige Angaben.")
        }
    }

    static func tusMessage(_ error: TusUploadError) -> String {
        switch error {
        case .server(let server): serverMessage(server)
        case .transport(let transport): hubClientMessage(.transport(transport))
        case .secret(let secret): hubClientMessage(.secret(secret))
        case .invalidSource, .sourceChanged:
            L10n.string("recorder.hub.error.source", "Das ausgewählte .dpvideo ist ungültig oder wurde während des Uploads verändert.")
        case .invalidChunkSize, .checkpointCorrupt, .invalidTusResponse:
            L10n.string("recorder.hub.error.uploadState", "Der gespeicherte Upload-Zustand ist ungültig und muss bewusst verworfen oder neu gestartet werden.")
        case .uploadExpired:
            L10n.string("recorder.hub.error.expired", "Der unvollständige Upload ist auf dem Hub abgelaufen.")
        case .uploadFailed, .uploadTerminated, .uploadNotWritable:
            L10n.string("recorder.hub.error.notWritable", "Der Hub kann diesen Upload nicht mehr fortsetzen.")
        case .offsetConflict:
            L10n.string("recorder.hub.error.offset", "Der lokale und der serverbestätigte Upload-Offset widersprechen sich.")
        case .checksumRejected:
            L10n.string("recorder.hub.error.checksum", "Der Hub hat die Prüfsumme eines Upload-Chunks abgelehnt.")
        case .paused:
            L10n.string("recorder.hub.upload.paused", "Der Upload ist pausiert; der bestätigte Checkpoint bleibt erhalten.")
        case .cancelled:
            L10n.string("recorder.hub.error.cancelled", "Der Upload wurde lokal abgebrochen; der bestätigte Checkpoint bleibt erhalten.")
        }
    }

    static func serverMessage(_ error: HubServerError) -> String {
        switch error.statusCode {
        case 401, 403:
            L10n.string("recorder.hub.error.authorization", "Der Hub hat die Autorisierung abgelehnt. Kopple diesen Mac bei Bedarf erneut.")
        case 409, 412:
            L10n.string("recorder.hub.error.conflict", "Der Hub-Zustand wurde zwischenzeitlich geändert. Lade ihn neu und wiederhole die Aktion bewusst.")
        case 413:
            L10n.string("recorder.hub.error.tooLarge", "Das .dpvideo überschreitet die Upload-Grenze dieses Hubs.")
        case 507:
            L10n.string("recorder.hub.error.storage", "Der Hub verfügt nicht über genügend freien Medienspeicher.")
        default:
            L10n.format("recorder.hub.error.http", "Der Hub hat die Anfrage mit HTTP %d abgelehnt.", error.statusCode)
        }
    }
}
