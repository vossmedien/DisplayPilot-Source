import Foundation
import XCTest
@testable import RecorderHub

final class HubAPIClientTests: XCTestCase {
    func testVideoPaginationUsesAdminReadContractAndRetriesOnlySafeGET() async throws {
        let transport = QueueTransport([
            .response(try jsonResponse(["error": "temporary"], status: 503)),
            .response(try jsonResponse(videoPageObject()))
        ])
        let sleeper = RecordingSleeper()
        let client = try makeClient(transport: transport, sleeper: sleeper)

        let page = try await client.listVideos(offset: 10, limit: 25, trash: true)

        XCTAssertEqual(page.page.offset, 10)
        XCTAssertEqual(page.page.limit, 25)
        XCTAssertEqual(page.videos.first?.title, "Synthetic Training")
        let requests = await transport.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].method, .get)
        XCTAssertEqual(requests[0].headers["Cookie"], "displaypilot_hub_session=synthetic-session")
        let components = try XCTUnwrap(URLComponents(url: requests[0].url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }), [
            "offset": "10", "limit": "25", "trash": "true"
        ])
        let delays = await sleeper.delays
        XCTAssertEqual(delays, [250])
    }

    func testETagIsRequiredAndForwardedAcrossMetadataMutation() async throws {
        let videoID = UUID()
        let firstETag = "\"dpvideo:\(videoID.uuidString.lowercased()):1\""
        let secondETag = "\"dpvideo:\(videoID.uuidString.lowercased()):2\""
        let transport = QueueTransport([
            .response(try jsonResponse(videoDetailObject(videoID: videoID, revision: 1), headers: ["ETag": firstETag])),
            .response(try jsonResponse(videoDetailObject(videoID: videoID, revision: 2), headers: ["ETag": secondETag]))
        ])
        let client = try makeClient(transport: transport)

        let original = try await client.video(videoID)
        let updated = try await client.updateMetadata(
            videoID: videoID,
            expectedETag: original.etag,
            patch: try HubVideoMetadataPatch(title: "Updated title")
        )

        XCTAssertEqual(original.etag.rawValue, firstETag)
        XCTAssertEqual(updated.etag.rawValue, secondETag)
        let requests = await transport.requests
        XCTAssertEqual(requests[1].method, .patch)
        XCTAssertEqual(requests[1].headers["If-Match"], firstETag)
        XCTAssertEqual(requests[1].headers["Origin"], "https://hub.example")
        XCTAssertEqual(requests[1].headers["X-CSRF-Token"], "synthetic-csrf")
        XCTAssertTrue(String(data: try XCTUnwrap(requests[1].body), encoding: .utf8)?.contains("Updated title") == true)
    }

    func testStaleETagConflictSurfacesCurrentServerValueWithoutWriteRetry() async throws {
        let videoID = UUID()
        let current = "\"dpvideo:\(videoID.uuidString.lowercased()):7\""
        let transport = QueueTransport([
            .response(try jsonResponse(
                ["error": "video_revision_conflict"],
                status: 409,
                headers: ["ETag": current]
            ))
        ])
        let client = try makeClient(transport: transport)
        let stale = try XCTUnwrap(HubETag(rawValue: "\"dpvideo:\(videoID.uuidString.lowercased()):6\""))

        do {
            _ = try await client.updateMetadata(
                videoID: videoID,
                expectedETag: stale,
                patch: try HubVideoMetadataPatch(description: "Conflict")
            )
            XCTFail("Expected optimistic-concurrency conflict")
        } catch HubClientError.server(let error) {
            XCTAssertEqual(error.statusCode, 409)
            XCTAssertEqual(error.code, "video_revision_conflict")
            XCTAssertEqual(error.currentETag, current)
        }
        let requestCount = await transport.requests.count
        XCTAssertEqual(requestCount, 1)
    }

    func testPermanentDeleteRequiresConfirmationBodyAndCurrentETag() async throws {
        let videoID = UUID()
        let etag = try XCTUnwrap(HubETag(rawValue: "\"dpvideo:\(videoID.uuidString.lowercased()):4\""))
        let transport = QueueTransport([.response(HubHTTPResponse(statusCode: 204))])
        let client = try makeClient(transport: transport)

        try await client.permanentlyDelete(videoID: videoID, expectedETag: etag)

        let requests = await transport.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.method, .delete)
        XCTAssertEqual(request.headers["If-Match"], etag.rawValue)
        let body = try XCTUnwrap(request.body)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(object["confirmVideoID"], videoID.uuidString.lowercased())
    }

    func testReadinessDecodesPrivacyReducedPublicStatusAtHTTP503() async throws {
        let transport = QueueTransport([.response(try jsonResponse([
            "status": "not_ready"
        ], status: 503))])
        let readiness = try await makeClient(transport: transport).readiness()
        XCTAssertFalse(readiness.ready)
        XCTAssertEqual(readiness.status, .notReady)
    }

    func testCurrentDeviceProvesStoredCredentialAgainstHub() async throws {
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let secrets = MemoryHubSecretStore()
        try await secrets.replaceDeviceCredential(try syntheticCredential(), endpointID: endpoint.identifier)
        let deviceID = UUID()
        let transport = QueueTransport([.response(try jsonResponse([
            "device": [
                "id": deviceID.uuidString.lowercased(),
                "deviceIdentifier": UUID().uuidString.lowercased(),
                "displayName": "Synthetic Mac",
                "appBuild": "500",
                "pairedAt": "2026-08-20T10:00:00.000Z",
                "lastSeenAt": "2026-08-20T10:05:00.000Z",
                "revokedAt": NSNull()
            ]
        ]))])
        let client = HubAPIClient(endpoint: endpoint, transport: transport, secretStore: secrets)

        let device = try await client.currentDevice()

        XCTAssertEqual(device.id, deviceID)
        let requests = await transport.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.url.path, "/api/v1/devices/self")
        XCTAssertEqual(request.headers["Authorization"], "Bearer dph_" + String(repeating: "a", count: 48))
    }

    func testCreatedShareKeepsRawTokenOutOfCodableModelsAndDescriptions() async throws {
        let shareID = UUID()
        let rawToken = "dps_" + String(repeating: "s", count: 48)
        let transport = QueueTransport([.response(try jsonResponse([
            "shareID": shareID.uuidString.lowercased(),
            "shareToken": rawToken,
            "expiresAt": "2026-09-01T10:00:00.000Z",
            "url": "/#/share/\(rawToken)"
        ], status: 201))])
        let client = try makeClient(transport: transport)
        let result = try await client.createShare(
            videoID: UUID(),
            password: try HubSecretPassword("synthetic-password", minimumLength: 12),
            expiresAt: Date(timeIntervalSince1970: 1_788_256_800)
        )

        XCTAssertEqual(result.shareID, shareID)
        XCTAssertFalse(result.description.contains(rawToken))
        XCTAssertEqual(result.token.withUnsafeSecretValue { $0 }, rawToken)
        let requests = await transport.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertFalse(request.description.contains("synthetic-password"))
        XCTAssertEqual(requests.count, 1)
    }

    private func makeClient(
        transport: QueueTransport,
        sleeper: RecordingSleeper = RecordingSleeper()
    ) throws -> HubAPIClient {
        HubAPIClient(
            endpoint: try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example"))),
            transport: transport,
            secretStore: MemoryHubSecretStore(),
            adminAuthorizer: TestAdminAuthorizer(),
            retryPolicy: HubRetryPolicy(maximumAttempts: 3, initialDelayMilliseconds: 250, maximumDelayMilliseconds: 1_000),
            clock: FixedHubClock(value: Date(timeIntervalSince1970: 1_787_200_000)),
            sleeper: sleeper
        )
    }

    private func videoPageObject() -> [String: Any] {
        [
            "videos": [[
                "videoID": UUID().uuidString.lowercased(),
                "title": "Synthetic Training",
                "description": "Safe fixture",
                "language": "de",
                "durationMs": 12_000,
                "contentRevision": 1,
                "currentRevisionID": UUID().uuidString.lowercased(),
                "currentMediaRevision": 1,
                "createdAt": "2026-08-20T10:00:00.000Z",
                "updatedAt": "2026-08-20T10:00:00.000Z",
                "deletedAt": NSNull(),
                "purgeAfter": NSNull(),
                "etag": "\"dpvideo:fixture:1\"",
                "posterURL": "/api/v1/videos/fixture/poster"
            ]],
            "page": ["offset": 10, "limit": 25, "total": 11, "hasMore": false]
        ]
    }

    private func videoDetailObject(videoID: UUID, revision: Int) -> [String: Any] {
        [
            "videoID": videoID.uuidString.lowercased(),
            "title": revision == 1 ? "Original" : "Updated title",
            "description": "Synthetic",
            "language": "de",
            "durationMs": 12_000,
            "contentRevision": revision,
            "currentRevisionID": UUID().uuidString.lowercased(),
            "currentMediaRevision": 1,
            "createdAt": "2026-08-20T10:00:00.000Z",
            "updatedAt": "2026-08-20T10:00:00.000Z",
            "deletedAt": NSNull(),
            "purgeAfter": NSNull(),
            "transcript": [],
            "chapters": [],
            "assets": NSNull()
        ]
    }
}
