import CryptoKit
import Foundation

public struct TusUploader: Sendable {
    public let endpoint: HubEndpoint
    private let executor: HubRequestExecutor
    private let checkpointStore: any TusCheckpointStore
    private let fileSource: any TusFileSource
    private let retryPolicy: HubRetryPolicy
    private let clock: any HubClock
    private let sleeper: any HubSleeper

    public init(
        endpoint: HubEndpoint,
        transport: any HubHTTPTransport,
        secretStore: any HubSecretStore,
        checkpointStore: any TusCheckpointStore,
        fileSource: any TusFileSource = LocalTusFileSource(),
        retryPolicy: HubRetryPolicy = HubRetryPolicy(),
        clock: any HubClock = SystemHubClock(),
        sleeper: any HubSleeper = SystemHubSleeper()
    ) {
        self.endpoint = endpoint
        self.checkpointStore = checkpointStore
        self.fileSource = fileSource
        self.retryPolicy = retryPolicy
        self.clock = clock
        self.sleeper = sleeper
        self.executor = HubRequestExecutor(
            endpoint: endpoint,
            transport: transport,
            secretStore: secretStore,
            adminAuthorizer: UnavailableHubAdminAuthorizer(),
            retryPolicy: retryPolicy,
            sleeper: sleeper
        )
    }

    public func capabilities() async throws -> TusCapabilities {
        let response = try await executor.send(
            HubHTTPRequest(
                method: .options,
                url: endpoint.apiURL(path: "/api/v1/uploads"),
                maximumResponseBytes: 0
            ),
            scope: .publicEndpoint,
            retry: .idempotent
        )
        guard response.statusCode == 204,
              response.header("tus-resumable") == "1.0.0",
              let maximum = response.header("tus-max-size").flatMap(Int64.init), maximum > 0
        else { throw TusUploadError.invalidTusResponse }
        return TusCapabilities(
            versions: Self.headerValues(response.header("tus-version")),
            extensions: Self.headerValues(response.header("tus-extension")),
            checksumAlgorithms: Self.headerValues(response.header("tus-checksum-algorithm")),
            maximumUploadBytes: maximum
        )
    }

    /// Uploads bounded chunks from disk. Pause, task cancellation, and local
    /// cancellation preserve the last server-acknowledged checkpoint. Only
    /// `terminate` removes the remote partial upload.
    public func upload(
        _ request: TusUploadRequest,
        control: TusUploadControl = TusUploadControl(),
        progress: @escaping @Sendable (TusUploadProgress) async -> Void = { _ in }
    ) async throws -> TusUploadResult {
        guard (1 ... 16 * 1_024 * 1_024).contains(request.chunkSize) else {
            throw TusUploadError.invalidChunkSize
        }
        try await checkCancellation(control)
        let source = try await mappedFileOperation { try await fileSource.identity(for: request.fileURL) }
        try validateSource(source, request: request)

        var checkpoint: TusUploadCheckpoint
        if let existing = try await checkpointStore.load(transferID: request.transferID) {
            checkpoint = try existing.validated(for: endpoint, transferID: request.transferID)
            guard checkpoint.source == source else { throw TusUploadError.sourceChanged }
            checkpoint = try await reconcile(checkpoint)
        } else {
            checkpoint = try await createCheckpoint(request: request, source: source)
        }

        if checkpoint.remoteState == .completed {
            guard let videoID = checkpoint.completedVideoID else {
                throw TusUploadError.invalidTusResponse
            }
            try await checkpointStore.remove(transferID: request.transferID)
            return TusUploadResult(
                transferID: request.transferID,
                uploadURL: checkpoint.uploadURL,
                videoID: videoID,
                totalBytes: checkpoint.uploadLength
            )
        }
        if checkpoint.remoteState == .validating {
            checkpoint = try await waitForWritableOrCompleted(checkpoint)
            if checkpoint.remoteState == .completed {
                guard let videoID = checkpoint.completedVideoID else {
                    throw TusUploadError.invalidTusResponse
                }
                try await checkpointStore.remove(transferID: request.transferID)
                return TusUploadResult(
                    transferID: request.transferID,
                    uploadURL: checkpoint.uploadURL,
                    videoID: videoID,
                    totalBytes: checkpoint.uploadLength
                )
            }
        }

        await progress(TusUploadProgress(
            transferID: request.transferID,
            bytesUploaded: checkpoint.uploadOffset,
            totalBytes: checkpoint.uploadLength
        ))

        while checkpoint.uploadOffset < checkpoint.uploadLength {
            try await checkCancellation(control)
            try assertNotExpired(checkpoint)
            let currentIdentity = try await mappedFileOperation { try await fileSource.identity(for: request.fileURL) }
            guard currentIdentity == source else { throw TusUploadError.sourceChanged }
            let remaining = checkpoint.uploadLength - checkpoint.uploadOffset
            let length = Int(min(Int64(request.chunkSize), remaining))
            let chunk = try await mappedFileOperation {
                try await fileSource.read(fileURL: request.fileURL, offset: checkpoint.uploadOffset, maximumLength: length)
            }
            guard !chunk.isEmpty, chunk.count == length else { throw TusUploadError.sourceChanged }
            let outcome = try await append(chunk: chunk, checkpoint: checkpoint)
            checkpoint.uploadOffset = outcome.offset
            checkpoint.remoteState = outcome.state
            checkpoint.expiresAt = outcome.expiresAt ?? checkpoint.expiresAt
            checkpoint.completedVideoID = outcome.videoID ?? checkpoint.completedVideoID
            checkpoint.updatedAt = clock.now()
            try await checkpointStore.save(checkpoint)
            await progress(TusUploadProgress(
                transferID: request.transferID,
                bytesUploaded: checkpoint.uploadOffset,
                totalBytes: checkpoint.uploadLength
            ))

            if checkpoint.remoteState == .validating {
                checkpoint = try await waitForWritableOrCompleted(checkpoint)
            }
            guard checkpoint.remoteState != .failed else { throw TusUploadError.uploadFailed }
            guard checkpoint.remoteState != .terminated else { throw TusUploadError.uploadTerminated }
        }

        let final = try await finishValidation(checkpoint, control: control)
        guard let videoID = final.completedVideoID else { throw TusUploadError.invalidTusResponse }
        try await checkpointStore.remove(transferID: request.transferID)
        return TusUploadResult(
            transferID: request.transferID,
            uploadURL: final.uploadURL,
            videoID: videoID,
            totalBytes: final.uploadLength
        )
    }

    public func terminate(transferID: UUID) async throws {
        guard let loaded = try await checkpointStore.load(transferID: transferID) else { return }
        let checkpoint = try loaded.validated(for: endpoint, transferID: transferID)
        let response = try await sendTus(
            method: .delete,
            url: checkpoint.uploadURL,
            retry: .never,
            maximumResponseBytes: 64 * 1_024
        )
        if response.statusCode == 204 || response.statusCode == 404 || response.statusCode == 410 {
            try await checkpointStore.remove(transferID: transferID)
            return
        }
        throw mapServer(response)
    }

    private func createCheckpoint(
        request: TusUploadRequest,
        source: TusUploadSourceIdentity
    ) async throws -> TusUploadCheckpoint {
        let fileName = source.standardizedFileURL.lastPathComponent
        let metadata = try uploadMetadata(fileName: fileName, mediaType: request.mediaType)
        let idempotencyKey = "dp_\(request.transferID.uuidString.lowercased())"
        let response = try await sendTus(
            method: .post,
            url: endpoint.apiURL(path: "/api/v1/uploads"),
            headers: [
                "Upload-Length": String(source.size),
                "Upload-Metadata": metadata,
                "Idempotency-Key": idempotencyKey
            ],
            retry: .idempotent,
            maximumResponseBytes: 64 * 1_024
        )
        guard response.statusCode == 201,
              let location = response.header("location"),
              let offset = response.header("upload-offset").flatMap(Int64.init),
              offset >= 0,
              offset <= source.size
        else {
            if response.statusCode != 201 { throw mapServer(response) }
            throw TusUploadError.invalidTusResponse
        }
        let checkpoint = TusUploadCheckpoint(
            transferID: request.transferID,
            endpointID: endpoint.identifier,
            source: source,
            uploadURL: try endpoint.resolveUploadLocation(location),
            idempotencyKey: idempotencyKey,
            uploadOffset: offset,
            uploadLength: source.size,
            expiresAt: response.header("upload-expires").flatMap(Self.parseHTTPDate),
            updatedAt: clock.now()
        )
        try await checkpointStore.save(checkpoint)
        return checkpoint
    }

    private func reconcile(_ checkpoint: TusUploadCheckpoint) async throws -> TusUploadCheckpoint {
        let response = try await sendTus(
            method: .head,
            url: checkpoint.uploadURL,
            retry: .idempotent,
            maximumResponseBytes: 0
        )
        if response.statusCode == 410 { throw TusUploadError.uploadExpired }
        guard response.statusCode == 200,
              let offset = response.header("upload-offset").flatMap(Int64.init),
              let length = response.header("upload-length").flatMap(Int64.init),
              length == checkpoint.uploadLength,
              offset >= 0,
              offset <= length,
              let stateValue = response.header("upload-state"),
              let state = TusUploadState(rawValue: stateValue)
        else {
            if response.statusCode != 200 { throw mapServer(response) }
            throw TusUploadError.invalidTusResponse
        }
        switch state {
        case .failed: throw TusUploadError.uploadFailed
        case .terminated: throw TusUploadError.uploadTerminated
        case .uploading, .validating, .completed: break
        }
        let rawVideoID = response.header("video-id")
        let completedVideoID = rawVideoID.flatMap(UUID.init(uuidString:))
        if rawVideoID != nil && completedVideoID == nil { throw TusUploadError.invalidTusResponse }
        if state == .completed {
            guard offset == length,
                  response.header("upload-complete") == "1",
                  completedVideoID != nil
            else { throw TusUploadError.invalidTusResponse }
        }
        var updated = checkpoint
        updated.uploadOffset = offset
        updated.remoteState = state
        updated.completedVideoID = completedVideoID ?? checkpoint.completedVideoID
        updated.expiresAt = response.header("upload-expires").flatMap(Self.parseHTTPDate) ?? checkpoint.expiresAt
        updated.updatedAt = clock.now()
        try await checkpointStore.save(updated)
        return updated
    }

    private func append(
        chunk: Data,
        checkpoint: TusUploadCheckpoint
    ) async throws -> (offset: Int64, state: TusUploadState, expiresAt: Date?, videoID: UUID?) {
        let expected = checkpoint.uploadOffset
        let accepted = expected + Int64(chunk.count)
        let checksum = Data(SHA256.hash(data: chunk)).base64EncodedString()

        for attempt in 1 ... retryPolicy.maximumAttempts {
            try Task.checkCancellation()
            let response: HubHTTPResponse
            do {
                response = try await sendTus(
                    method: .patch,
                    url: checkpoint.uploadURL,
                    headers: [
                        "Content-Type": "application/offset+octet-stream",
                        "Upload-Offset": String(expected),
                        "Upload-Checksum": "sha256 \(checksum)"
                    ],
                    body: chunk,
                    retry: .never,
                    maximumResponseBytes: 64 * 1_024
                )
            } catch TusUploadError.transport(let transportError) {
                if transportError == .cancelled { throw TusUploadError.cancelled }
                guard transportError == .timeout || transportError == .networkUnavailable else { throw TusUploadError.transport(transportError) }
                let recovered = try await recoverAmbiguousPatch(checkpoint, expected: expected, accepted: accepted)
                if recovered.offset == accepted { return recovered }
                guard attempt < retryPolicy.maximumAttempts else {
                    throw TusUploadError.offsetConflict(expected: accepted, remote: recovered.offset)
                }
                try await backoff(attempt: attempt + 1)
                continue
            }

            if response.statusCode == 204 {
                guard let offset = response.header("upload-offset").flatMap(Int64.init), offset == accepted else {
                    throw TusUploadError.invalidTusResponse
                }
                let isComplete = response.header("upload-complete") == "1"
                let rawVideoID = response.header("video-id")
                let videoID = rawVideoID.flatMap(UUID.init(uuidString:))
                if rawVideoID != nil && videoID == nil { throw TusUploadError.invalidTusResponse }
                if isComplete {
                    guard offset == checkpoint.uploadLength, videoID != nil else {
                        throw TusUploadError.invalidTusResponse
                    }
                }
                let state: TusUploadState = isComplete ? .completed : .uploading
                return (offset, state, response.header("upload-expires").flatMap(Self.parseHTTPDate), videoID)
            }
            if response.statusCode == 410 { throw TusUploadError.uploadExpired }
            if response.statusCode == 460 { throw TusUploadError.checksumRejected }
            if response.statusCode == 409 || response.statusCode == 429 || (500 ... 599).contains(response.statusCode) {
                let recovered = try await recoverAmbiguousPatch(checkpoint, expected: expected, accepted: accepted)
                if recovered.offset == accepted { return recovered }
                guard recovered.offset == expected else {
                    throw TusUploadError.offsetConflict(expected: expected, remote: recovered.offset)
                }
                guard attempt < retryPolicy.maximumAttempts else { throw mapServer(response) }
                try await backoff(attempt: attempt + 1, response: response)
                continue
            }
            throw mapServer(response)
        }
        throw TusUploadError.offsetConflict(expected: accepted, remote: expected)
    }

    /// A fully transferred TUS resource is not a successful Hub upload until
    /// package validation and atomic media promotion have produced a Video-ID.
    /// If the validation worker was busy after the final data PATCH, the Hub
    /// intentionally leaves the resource writable at its full offset. An empty
    /// PATCH retries only that finalization step without duplicating file data.
    private func finishValidation(
        _ checkpoint: TusUploadCheckpoint,
        control: TusUploadControl
    ) async throws -> TusUploadCheckpoint {
        var current = checkpoint
        for attempt in 1 ... retryPolicy.maximumAttempts {
            try await checkCancellation(control)
            if current.remoteState == .completed {
                guard current.uploadOffset == current.uploadLength,
                      current.completedVideoID != nil
                else { throw TusUploadError.invalidTusResponse }
                return current
            }
            try assertNotExpired(current)

            if current.remoteState == .validating {
                current = try await waitForWritableOrCompleted(current)
                if current.remoteState == .completed {
                    guard current.uploadOffset == current.uploadLength,
                          current.completedVideoID != nil
                    else { throw TusUploadError.invalidTusResponse }
                    return current
                }
            }
            guard current.remoteState == .uploading,
                  current.uploadOffset == current.uploadLength
            else { throw TusUploadError.uploadNotWritable }

            let outcome = try await append(chunk: Data(), checkpoint: current)
            current.uploadOffset = outcome.offset
            current.remoteState = outcome.state
            current.expiresAt = outcome.expiresAt ?? current.expiresAt
            current.completedVideoID = outcome.videoID ?? current.completedVideoID
            current.updatedAt = clock.now()
            try await checkpointStore.save(current)

            if current.remoteState == .completed {
                guard current.uploadOffset == current.uploadLength,
                      current.completedVideoID != nil
                else { throw TusUploadError.invalidTusResponse }
                return current
            }
            guard attempt < retryPolicy.maximumAttempts else { break }
            try await backoff(attempt: attempt + 1)
        }
        throw TusUploadError.uploadNotWritable
    }

    private func recoverAmbiguousPatch(
        _ checkpoint: TusUploadCheckpoint,
        expected: Int64,
        accepted: Int64
    ) async throws -> (offset: Int64, state: TusUploadState, expiresAt: Date?, videoID: UUID?) {
        let remote = try await reconcile(checkpoint)
        guard remote.uploadOffset == expected || remote.uploadOffset == accepted else {
            throw TusUploadError.offsetConflict(expected: expected, remote: remote.uploadOffset)
        }
        return (remote.uploadOffset, remote.remoteState, remote.expiresAt, remote.completedVideoID)
    }

    private func waitForWritableOrCompleted(_ checkpoint: TusUploadCheckpoint) async throws -> TusUploadCheckpoint {
        var current = checkpoint
        for attempt in 1 ... retryPolicy.maximumAttempts {
            current = try await reconcile(current)
            if current.remoteState == .completed || current.remoteState == .uploading { return current }
            guard attempt < retryPolicy.maximumAttempts else { break }
            try await backoff(attempt: attempt + 1)
        }
        throw TusUploadError.uploadNotWritable
    }

    private func sendTus(
        method: HubHTTPMethod,
        url: URL,
        headers: [String: String] = [:],
        body: Data? = nil,
        retry: HubRetrySafety,
        maximumResponseBytes: Int
    ) async throws -> HubHTTPResponse {
        var values = headers
        values["Tus-Resumable"] = "1.0.0"
        values["Accept"] = "application/json"
        do {
            return try await executor.send(
                HubHTTPRequest(
                    method: method,
                    url: url,
                    headers: values,
                    body: body,
                    maximumResponseBytes: maximumResponseBytes
                ),
                scope: .device,
                retry: retry
            )
        } catch HubClientError.transport(let error) {
            throw TusUploadError.transport(error)
        } catch HubClientError.secret(let error) {
            throw TusUploadError.secret(error)
        } catch HubClientError.server(let error) {
            throw TusUploadError.server(error)
        }
    }

    private func mapServer(_ response: HubHTTPResponse) -> TusUploadError {
        .server(HubRequestExecutor.serverError(response))
    }

    private func uploadMetadata(fileName: String, mediaType: String) throws -> String {
        guard !fileName.isEmpty,
              fileName.count <= 255,
              fileName.lowercased().hasSuffix(".dpvideo"),
              !fileName.contains("/"),
              !fileName.contains("\\"),
              !fileName.contains("\0"),
              mediaType == TusUploadRequest.dpvideoMediaType || mediaType == "application/zip"
        else { throw TusUploadError.invalidSource }
        return [
            "filename \(Data(fileName.utf8).base64EncodedString())",
            "filetype \(Data(mediaType.utf8).base64EncodedString())"
        ].joined(separator: ",")
    }

    private func validateSource(_ source: TusUploadSourceIdentity, request: TusUploadRequest) throws {
        guard source.size > 0,
              source.standardizedFileURL == request.fileURL.standardizedFileURL,
              source.standardizedFileURL.pathExtension.lowercased() == "dpvideo"
        else { throw TusUploadError.invalidSource }
    }

    private func assertNotExpired(_ checkpoint: TusUploadCheckpoint) throws {
        if let expiresAt = checkpoint.expiresAt, expiresAt <= clock.now() {
            throw TusUploadError.uploadExpired
        }
    }

    private func checkCancellation(_ control: TusUploadControl) async throws {
        if Task.isCancelled { throw TusUploadError.cancelled }
        try await control.check()
    }

    private func backoff(attempt: Int, response: HubHTTPResponse? = nil) async throws {
        let retryAfter = response?.header("retry-after").flatMap(Int.init).map { min(max($0 * 1_000, 0), 60_000) }
        do { try await sleeper.sleep(milliseconds: retryAfter ?? retryPolicy.delay(beforeAttempt: attempt)) }
        catch { throw TusUploadError.cancelled }
    }

    private func mappedFileOperation<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async throws -> Value {
        do { return try await operation() }
        catch let error as TusUploadError { throw error }
        catch { throw TusUploadError.invalidSource }
    }

    private static func headerValues(_ value: String?) -> Set<String> {
        Set((value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    private static func parseHTTPDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value)
    }
}
