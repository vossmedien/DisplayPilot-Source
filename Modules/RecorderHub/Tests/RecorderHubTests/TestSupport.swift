import Foundation
@testable import RecorderHub

actor MemoryHubSecretStore: HubSecretStore {
    private var credentials: [String: HubDeviceCredential] = [:]
    private(set) var replacements = 0
    private(set) var removals = 0

    func loadDeviceCredential(endpointID: String) async throws -> HubDeviceCredential? {
        credentials[endpointID]
    }

    func replaceDeviceCredential(_ credential: HubDeviceCredential, endpointID: String) async throws {
        credentials[endpointID] = credential
        replacements += 1
    }

    func removeDeviceCredential(endpointID: String) async throws {
        credentials.removeValue(forKey: endpointID)
        removals += 1
    }

    func rawToken(endpointID: String) -> String? {
        credentials[endpointID]?.token.withUnsafeSecretValue { $0 }
    }
}

struct FixedHubClock: HubClock {
    let value: Date
    func now() -> Date { value }
}

actor RecordingSleeper: HubSleeper {
    private(set) var delays: [Int] = []
    func sleep(milliseconds: Int) async throws { delays.append(milliseconds) }
}

struct TestAdminAuthorizer: HubAdminAuthorizing {
    func headers(for endpoint: HubEndpoint, write: Bool) async throws -> [String: String] {
        if write {
            return [
                "Cookie": "displaypilot_hub_session=synthetic-session",
                "Origin": endpoint.baseURL.absoluteString.dropLast().description,
                "X-CSRF-Token": "synthetic-csrf"
            ]
        }
        return ["Cookie": "displaypilot_hub_session=synthetic-session"]
    }
}

actor QueueTransport: HubHTTPTransport {
    enum Step: Sendable {
        case response(HubHTTPResponse)
        case failure(HubTransportError)
    }

    private var steps: [Step]
    private(set) var requests: [HubHTTPRequest] = []

    init(_ steps: [Step]) { self.steps = steps }

    func execute(_ request: HubHTTPRequest) async throws -> HubHTTPResponse {
        requests.append(request)
        guard !steps.isEmpty else { throw HubTransportError.invalidResponse }
        switch steps.removeFirst() {
        case .response(let response): return response
        case .failure(let error): throw error
        }
    }
}

actor MemoryTusCheckpointStore: TusCheckpointStore {
    private var values: [UUID: TusUploadCheckpoint] = [:]
    private(set) var saveCount = 0

    func load(transferID: UUID) async throws -> TusUploadCheckpoint? { values[transferID] }

    func save(_ checkpoint: TusUploadCheckpoint) async throws {
        values[checkpoint.transferID] = checkpoint
        saveCount += 1
    }

    func remove(transferID: UUID) async throws { values.removeValue(forKey: transferID) }
}

func syntheticCredential() throws -> HubDeviceCredential {
    HubDeviceCredential(
        token: try HubDeviceToken("dph_" + String(repeating: "a", count: 48))
    )
}

func jsonResponse(_ object: Any, status: Int = 200, headers: [String: String] = [:]) throws -> HubHTTPResponse {
    HubHTTPResponse(
        statusCode: status,
        headers: headers,
        body: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    )
}

func temporaryDirectory(_ suffix: String = UUID().uuidString) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("displaypilot-recorderhub-tests-\(suffix)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
