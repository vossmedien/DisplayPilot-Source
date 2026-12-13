import CryptoKit
import Foundation
import XCTest
@testable import RecorderHub

final class TusUploaderTests: XCTestCase {
    func testCapabilitiesAndBoundedChunkUploadUseChecksumAndOffsetCAS() async throws {
        let fixture = try makeFile(Data("0123456789".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness()
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 4)
        let capabilities = try await harness.uploader.capabilities()

        XCTAssertEqual(capabilities.versions, ["1.0.0"])
        XCTAssertTrue(capabilities.extensions.contains("checksum"))
        XCTAssertEqual(capabilities.checksumAlgorithms, ["sha1", "sha256"])

        let result = try await harness.uploader.upload(request)
        let received = await harness.server.received
        let patchSizes = await harness.server.patchSizes
        let checksumCount = await harness.server.validChecksumCount
        let videoID = harness.server.videoID
        let stored = try await harness.checkpoints.load(transferID: request.transferID)

        XCTAssertEqual(received, Data("0123456789".utf8))
        XCTAssertEqual(patchSizes, [4, 4, 2])
        XCTAssertEqual(checksumCount, 3)
        XCTAssertEqual(result.totalBytes, 10)
        XCTAssertEqual(result.videoID, videoID)
        XCTAssertNil(stored)
    }

    func testPauseAndFreshUploaderResumeFromDurableHEADOffsetWithoutRecreation() async throws {
        let payload = Data("abcdefghijkl".utf8)
        let fixture = try makeFile(payload)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness()
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 4)
        let control = TusUploadControl()

        do {
            _ = try await harness.uploader.upload(request, control: control) { progress in
                if progress.bytesUploaded == 4 { await control.pause() }
            }
            XCTFail("Expected pause")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .paused)
        }
        let paused = try await harness.checkpoints.load(transferID: request.transferID)
        XCTAssertEqual(paused?.uploadOffset, 4)

        let restarted = TusUploader(
            endpoint: harness.endpoint,
            transport: harness.server,
            secretStore: harness.secrets,
            checkpointStore: harness.checkpoints,
            retryPolicy: testRetryPolicy,
            clock: testClock,
            sleeper: RecordingSleeper()
        )
        let result = try await restarted.upload(request)
        let received = await harness.server.received
        let createCount = await harness.server.createCount
        let headCount = await harness.server.headCount
        let stored = try await harness.checkpoints.load(transferID: request.transferID)

        XCTAssertEqual(result.totalBytes, Int64(payload.count))
        XCTAssertEqual(received, payload)
        XCTAssertEqual(createCount, 1)
        XCTAssertGreaterThanOrEqual(headCount, 1)
        XCTAssertNil(stored)
    }

    func testAmbiguousPatchFailureHEADReconcilesAcceptedChunkWithoutDuplicateBytes() async throws {
        let payload = Data("ambiguous-transfer".utf8)
        let fixture = try makeFile(payload)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness(failAfterAcceptOnce: true)
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 5)

        _ = try await harness.uploader.upload(request)
        let received = await harness.server.received
        let headCount = await harness.server.headCount
        let acceptedBytes = await harness.server.acceptedBytes

        XCTAssertEqual(received, payload)
        XCTAssertGreaterThanOrEqual(headCount, 1)
        XCTAssertEqual(acceptedBytes, Int64(payload.count))
    }

    func testAmbiguousFinalPatchRecoversCompletedVideoIDFromHEAD() async throws {
        let fixture = try makeFile(Data("final".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness(failAfterAcceptOnce: true)
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 16)

        let result = try await harness.uploader.upload(request)
        let videoID = harness.server.videoID

        XCTAssertEqual(result.videoID, videoID)
    }

    func testFullOffsetUploadingRetriesEmptyFinalPatchUntilHubPublishesVideo() async throws {
        let payload = Data("validate-after-transfer".utf8)
        let fixture = try makeFile(payload)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness(validationBusyAttempts: 1)
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 64)

        let result = try await harness.uploader.upload(request)
        let patchSizes = await harness.server.patchSizes
        let received = await harness.server.received
        let stored = try await harness.checkpoints.load(transferID: request.transferID)

        XCTAssertEqual(result.videoID, harness.server.videoID)
        XCTAssertEqual(patchSizes, [payload.count, 0])
        XCTAssertEqual(received, payload)
        XCTAssertNil(stored)
    }

    func testFullOffsetWithoutPublishedVideoFailsClosedAndKeepsCheckpoint() async throws {
        let payload = Data("validation-stays-busy".utf8)
        let fixture = try makeFile(payload)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness(validationBusyAttempts: 10)
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 64)

        do {
            _ = try await harness.uploader.upload(request)
            XCTFail("Expected unpublished upload to remain incomplete")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .uploadNotWritable)
        }

        let stored = try await harness.checkpoints.load(transferID: request.transferID)
        let received = await harness.server.received
        XCTAssertEqual(stored?.uploadOffset, Int64(payload.count))
        XCTAssertEqual(stored?.remoteState, .uploading)
        XCTAssertNil(stored?.completedVideoID)
        XCTAssertEqual(received, payload)
    }

    func testMissingDeviceCredentialFailsBeforeRemoteCreationWithoutFallback() async throws {
        let fixture = try makeFile(Data("no-credential".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let server = StatefulTusTransport(endpoint: endpoint, failAfterAcceptOnce: false)
        let checkpoints = MemoryTusCheckpointStore()
        let uploader = TusUploader(
            endpoint: endpoint,
            transport: server,
            secretStore: MemoryHubSecretStore(),
            checkpointStore: checkpoints,
            retryPolicy: testRetryPolicy,
            clock: testClock,
            sleeper: RecordingSleeper()
        )
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 4)

        do {
            _ = try await uploader.upload(request)
            XCTFail("Expected missing device credential")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .secret(.credentialMissing))
        }
        let createCount = await server.createCount
        let stored = try await checkpoints.load(transferID: request.transferID)
        XCTAssertEqual(createCount, 0)
        XCTAssertNil(stored)
    }

    func testDeviceUnauthorizedResponseForgetsDurableCredential() async throws {
        let fixture = try makeFile(Data("revoked-credential".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let transport = QueueTransport([
            .response(try jsonResponse(["error": "device_token_invalid"], status: 401))
        ])
        let secrets = MemoryHubSecretStore()
        try await secrets.replaceDeviceCredential(try syntheticCredential(), endpointID: endpoint.identifier)
        let uploader = TusUploader(
            endpoint: endpoint,
            transport: transport,
            secretStore: secrets,
            checkpointStore: MemoryTusCheckpointStore(),
            retryPolicy: testRetryPolicy,
            clock: testClock,
            sleeper: RecordingSleeper()
        )

        do {
            _ = try await uploader.upload(TusUploadRequest(fileURL: fixture.file, chunkSize: 4))
            XCTFail("Expected device authorization rejection")
        } catch TusUploadError.server(let error) {
            XCTAssertEqual(error.statusCode, 401)
            XCTAssertEqual(error.code, "device_token_invalid")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let storedToken = await secrets.rawToken(endpointID: endpoint.identifier)
        let removalCount = await secrets.removals
        XCTAssertNil(storedToken)
        XCTAssertEqual(removalCount, 1)
    }

    func testCancellationPreservesCheckpointAndExplicitTerminationRemovesRemotePartial() async throws {
        let fixture = try makeFile(Data("cancel-and-terminate".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness()
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 6)
        let control = TusUploadControl()

        do {
            _ = try await harness.uploader.upload(request, control: control) { progress in
                if progress.bytesUploaded == 6 { await control.cancel() }
            }
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .cancelled)
        }
        let cancelledCheckpoint = try await harness.checkpoints.load(transferID: request.transferID)
        XCTAssertEqual(cancelledCheckpoint?.uploadOffset, 6)

        try await harness.uploader.terminate(transferID: request.transferID)
        let state = await harness.server.state
        let deleteCount = await harness.server.deleteCount
        let terminatedCheckpoint = try await harness.checkpoints.load(transferID: request.transferID)
        XCTAssertEqual(state, .terminated)
        XCTAssertEqual(deleteCount, 1)
        XCTAssertNil(terminatedCheckpoint)
    }

    func testRemoteExpirationFailsClosedAndKeepsCheckpointForExplicitRecoveryDecision() async throws {
        let fixture = try makeFile(Data("expired-upload".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness()
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 4)
        let control = TusUploadControl()
        do {
            _ = try await harness.uploader.upload(request, control: control) { progress in
                if progress.bytesUploaded == 4 { await control.pause() }
            }
        } catch {
            XCTAssertEqual(error as? TusUploadError, .paused)
        }
        await harness.server.setExpired(true)

        do {
            _ = try await harness.uploader.upload(request)
            XCTFail("Expected remote expiration")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .uploadExpired)
        }
        let stored = try await harness.checkpoints.load(transferID: request.transferID)
        XCTAssertNotNil(stored)
    }

    func testSourceMutationAfterPauseIsRejectedBeforeAnotherChunk() async throws {
        let fixture = try makeFile(Data("source-before-change".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let harness = try await makeHarness()
        let request = TusUploadRequest(fileURL: fixture.file, chunkSize: 6)
        let control = TusUploadControl()
        do {
            _ = try await harness.uploader.upload(request, control: control) { progress in
                if progress.bytesUploaded == 6 { await control.pause() }
            }
        } catch {
            XCTAssertEqual(error as? TusUploadError, .paused)
        }
        try Data("different-source-size".utf8).write(to: fixture.file, options: .atomic)

        do {
            _ = try await harness.uploader.upload(request)
            XCTFail("Expected source identity rejection")
        } catch {
            XCTAssertEqual(error as? TusUploadError, .sourceChanged)
        }
    }

    private var testClock: FixedHubClock {
        FixedHubClock(value: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private var testRetryPolicy: HubRetryPolicy {
        HubRetryPolicy(maximumAttempts: 3, initialDelayMilliseconds: 0, maximumDelayMilliseconds: 0)
    }

    private func makeHarness(
        failAfterAcceptOnce: Bool = false,
        validationBusyAttempts: Int = 0
    ) async throws -> (
        endpoint: HubEndpoint,
        uploader: TusUploader,
        server: StatefulTusTransport,
        secrets: MemoryHubSecretStore,
        checkpoints: MemoryTusCheckpointStore
    ) {
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let server = StatefulTusTransport(
            endpoint: endpoint,
            failAfterAcceptOnce: failAfterAcceptOnce,
            validationBusyAttempts: validationBusyAttempts
        )
        let secrets = MemoryHubSecretStore()
        try await secrets.replaceDeviceCredential(try syntheticCredential(), endpointID: endpoint.identifier)
        let checkpoints = MemoryTusCheckpointStore()
        let uploader = TusUploader(
            endpoint: endpoint,
            transport: server,
            secretStore: secrets,
            checkpointStore: checkpoints,
            retryPolicy: testRetryPolicy,
            clock: testClock,
            sleeper: RecordingSleeper()
        )
        return (endpoint, uploader, server, secrets, checkpoints)
    }

    private func makeFile(_ data: Data) throws -> (root: URL, file: URL) {
        let root = try temporaryDirectory()
        let file = root.appendingPathComponent("synthetic.dpvideo")
        try data.write(to: file)
        return (root, file)
    }
}

private actor StatefulTusTransport: HubHTTPTransport {
    let endpoint: HubEndpoint
    let videoID = UUID()
    private(set) var received = Data()
    private(set) var patchSizes: [Int] = []
    private(set) var validChecksumCount = 0
    private(set) var createCount = 0
    private(set) var headCount = 0
    private(set) var deleteCount = 0
    private(set) var acceptedBytes: Int64 = 0
    private(set) var state: TusUploadState = .uploading
    private var uploadLength: Int64 = 0
    private var failAfterAcceptOnce: Bool
    private var validationBusyAttempts: Int
    private var expired = false
    private let uploadID = UUID()

    init(endpoint: HubEndpoint, failAfterAcceptOnce: Bool, validationBusyAttempts: Int = 0) {
        self.endpoint = endpoint
        self.failAfterAcceptOnce = failAfterAcceptOnce
        self.validationBusyAttempts = validationBusyAttempts
    }

    func setExpired(_ value: Bool) { expired = value }

    func execute(_ request: HubHTTPRequest) async throws -> HubHTTPResponse {
        switch request.method {
        case .options:
            return HubHTTPResponse(statusCode: 204, headers: [
                "Tus-Resumable": "1.0.0",
                "Tus-Version": "1.0.0",
                "Tus-Extension": "creation,expiration,checksum,termination",
                "Tus-Checksum-Algorithm": "sha1,sha256",
                "Tus-Max-Size": "1073741824"
            ])
        case .post:
            try assertDeviceHeaders(request)
            createCount += 1
            guard let length = header("upload-length", request).flatMap(Int64.init), length > 0,
                  header("idempotency-key", request)?.hasPrefix("dp_") == true,
                  header("upload-metadata", request)?.contains("filename ") == true
            else { return try error(400, "invalid_create") }
            if uploadLength == 0 { uploadLength = length }
            guard uploadLength == length else { return try error(409, "idempotency_key_conflict") }
            return HubHTTPResponse(statusCode: 201, headers: commonHeaders().merging([
                "Location": "/api/v1/uploads/\(uploadID.uuidString.lowercased())"
            ]) { _, new in new })
        case .head:
            try assertDeviceHeaders(request)
            headCount += 1
            if expired { return try error(410, "tus_upload_expired") }
            return HubHTTPResponse(statusCode: 200, headers: commonHeaders())
        case .patch:
            try assertDeviceHeaders(request)
            guard state == .uploading else { return try error(409, "tus_upload_not_writable") }
            guard let expected = header("upload-offset", request).flatMap(Int64.init), expected == acceptedBytes else {
                return HubHTTPResponse(statusCode: 409, headers: ["Upload-Offset": String(acceptedBytes)])
            }
            let chunk = request.body ?? Data()
            guard (!chunk.isEmpty || acceptedBytes == uploadLength),
                  header("content-type", request) == "application/offset+octet-stream",
                  header("tus-resumable", request) == "1.0.0"
            else { return try error(400, "invalid_patch") }
            let actualChecksum = Data(SHA256.hash(data: chunk)).base64EncodedString()
            guard header("upload-checksum", request) == "sha256 \(actualChecksum)" else {
                return try error(460, "tus_checksum_mismatch")
            }
            validChecksumCount += 1
            patchSizes.append(chunk.count)
            received.append(chunk)
            acceptedBytes += Int64(chunk.count)
            if acceptedBytes == uploadLength, validationBusyAttempts > 0 {
                validationBusyAttempts -= 1
                state = .uploading
                return try error(503, "tus_validation_busy")
            }
            state = acceptedBytes == uploadLength ? .completed : .uploading
            if failAfterAcceptOnce {
                failAfterAcceptOnce = false
                throw HubTransportError.networkUnavailable
            }
            var headers = commonHeaders()
            if state == .completed {
                headers["Upload-Complete"] = "1"
                headers["Video-ID"] = videoID.uuidString.lowercased()
            }
            return HubHTTPResponse(statusCode: 204, headers: headers)
        case .delete:
            try assertDeviceHeaders(request)
            deleteCount += 1
            state = .terminated
            return HubHTTPResponse(statusCode: 204, headers: ["Tus-Resumable": "1.0.0"])
        default:
            return try error(405, "method_not_allowed")
        }
    }

    private func commonHeaders() -> [String: String] {
        var headers = [
            "Tus-Resumable": "1.0.0",
            "Upload-Offset": String(acceptedBytes),
            "Upload-Length": String(uploadLength),
            "Upload-State": state.rawValue,
            "Upload-Expires": "Wed, 01 Jan 2031 00:00:00 GMT"
        ]
        if state == .completed {
            headers["Upload-Complete"] = "1"
            headers["Video-ID"] = videoID.uuidString.lowercased()
        }
        return headers
    }

    private func assertDeviceHeaders(_ request: HubHTTPRequest) throws {
        guard header("authorization", request)?.hasPrefix("Bearer dph_") == true,
              header("tus-resumable", request) == "1.0.0"
        else { throw HubTransportError.invalidResponse }
    }

    private func header(_ name: String, _ request: HubHTTPRequest) -> String? {
        request.headers.first { $0.key.lowercased() == name.lowercased() }?.value
    }

    private func error(_ status: Int, _ code: String) throws -> HubHTTPResponse {
        try jsonResponse(["error": code], status: status)
    }
}
