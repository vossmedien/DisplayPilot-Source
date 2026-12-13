import Foundation
import XCTest
@testable import RecorderHub

final class SecretAndPairingTests: XCTestCase {
    func testPairingAtomicallyStoresAndRotatesRedactedDeviceCredential() async throws {
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let firstToken = "dph_" + String(repeating: "a", count: 48)
        let secondToken = "dph_" + String(repeating: "b", count: 48)
        let deviceID = UUID()
        let transport = QueueTransport([
            .response(try pairingResponse(token: firstToken, deviceID: deviceID, appBuild: "500")),
            .response(try pairingResponse(token: secondToken, deviceID: deviceID, appBuild: "501"))
        ])
        let secrets = MemoryHubSecretStore()
        let client = HubAPIClient(
            endpoint: endpoint,
            transport: transport,
            secretStore: secrets,
            clock: FixedHubClock(value: Date(timeIntervalSince1970: 1_787_200_000)),
            sleeper: RecordingSleeper()
        )

        _ = try await client.pair(
            code: HubPairingCode("ABCD-EFGH"),
            deviceIdentifier: deviceID,
            displayName: "Synthetic Mac",
            appBuild: "500"
        )
        let storedFirst = await secrets.rawToken(endpointID: endpoint.identifier)
        XCTAssertEqual(storedFirst, firstToken)

        _ = try await client.pair(
            code: HubPairingCode("JKLM-NPQR"),
            deviceIdentifier: deviceID,
            displayName: "Synthetic Mac",
            appBuild: "501"
        )
        let storedSecond = await secrets.rawToken(endpointID: endpoint.identifier)
        let replacementCount = await secrets.replacements
        XCTAssertEqual(storedSecond, secondToken)
        XCTAssertEqual(replacementCount, 2)

        let requests = await transport.requests
        XCTAssertEqual(requests.count, 2)
        let firstBody = try XCTUnwrap(requests[0].body)
        let secondBody = try XCTUnwrap(requests[1].body)
        let firstObject = try XCTUnwrap(JSONSerialization.jsonObject(with: firstBody) as? [String: Any])
        let secondObject = try XCTUnwrap(JSONSerialization.jsonObject(with: secondBody) as? [String: Any])
        XCTAssertNil(firstObject["existingDeviceToken"])
        XCTAssertEqual(secondObject["existingDeviceToken"] as? String, firstToken)
        XCTAssertFalse(requests[0].description.contains(firstToken))
        XCTAssertFalse(requests[1].description.contains(firstToken))
        XCTAssertFalse(requests[1].description.contains(secondToken))
        XCTAssertFalse(String(describing: try HubPairingCode("ABCD-EFGH")).contains("ABCDEFGH"))
        XCTAssertFalse(String(describing: try HubDeviceToken(firstToken)).contains(firstToken))
    }

    func testCredentialRemainsUsableUntilTheHubRevokesIt() throws {
        let token = try HubDeviceToken("dph_" + String(repeating: "x", count: 48))
        let credential = HubDeviceCredential(token: token)
        XCTAssertEqual(
            credential.authorizationHeader,
            "Bearer dph_" + String(repeating: "x", count: 48)
        )
    }

    func testSecretTypesRejectMalformedValuesAndNeverExposeRawDescriptions() throws {
        XCTAssertThrowsError(try HubPairingCode("AAAA-0000"))
        XCTAssertThrowsError(try HubDeviceToken("short"))
        XCTAssertThrowsError(try HubShareToken("dps_short"))
        XCTAssertThrowsError(try HubSecretPassword("short", minimumLength: 12))

        let password = try HubSecretPassword("synthetic-password", minimumLength: 12)
        XCTAssertEqual(String(describing: password), "<redacted-password>")
        XCTAssertEqual(String(reflecting: password), "<redacted-password>")
    }

    private func pairingResponse(token: String, deviceID: UUID, appBuild: String) throws -> HubHTTPResponse {
        try jsonResponse([
            "device": [
                "id": UUID().uuidString.lowercased(),
                "deviceIdentifier": deviceID.uuidString.lowercased(),
                "displayName": "Synthetic Mac",
                "appBuild": appBuild,
                "pairedAt": "2026-08-20T10:00:00.000Z",
                "lastSeenAt": "2026-08-20T10:00:00.000Z",
                "revokedAt": NSNull()
            ],
            "deviceToken": token
        ])
    }
}
