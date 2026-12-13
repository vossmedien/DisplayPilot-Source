import Foundation

actor PasteMCPPinboardClient: PastePinboardDiscovering, PasteHistoryDiscovering {
    let transport: any PasteMCPTransporting
    let maximumSearchRequestCount: Int
    let detailConcurrency: Int
    let readinessRetryDelays: [Duration]
    let now: @Sendable () -> Date
    private var nextRequestIdentifier = 1

    init(
        transport: any PasteMCPTransporting = PasteMCPHTTPTransport(),
        maximumSearchRequestCount: Int = 128,
        detailConcurrency: Int = 2,
        readinessRetryDelays: [Duration] = [
            .milliseconds(250),
            .milliseconds(750),
            .milliseconds(1_500)
        ],
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.transport = transport
        self.maximumSearchRequestCount = max(maximumSearchRequestCount, 1)
        self.detailConcurrency = min(max(detailConcurrency, 1), 2)
        self.readinessRetryDelays = readinessRetryDelays
        self.now = now
    }

    func pinboards(using connection: PasteMCPConnection) async throws -> [PastePinboardDescriptor] {
        try await withServerReadinessRetry {
            try await self.loadPinboards(using: connection)
        }
    }

    private func loadPinboards(using connection: PasteMCPConnection) async throws -> [PastePinboardDescriptor] {
        let sessionIdentifier = try await initializeSession(using: connection)
        let tools = try await request(
            method: "tools/list",
            params: [:],
            connection: connection,
            sessionIdentifier: sessionIdentifier
        )
        let toolName = try PasteMCPResponseParser.readOnlyPinboardToolName(in: tools.data)
        let result = try await request(
            method: "tools/call",
            params: ["name": toolName, "arguments": [:]],
            connection: connection,
            sessionIdentifier: sessionIdentifier
        )
        return try PasteMCPResponseParser.pinboards(in: result.data)
    }

    func withServerReadinessRetry<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async throws -> Value {
        for delay in readinessRetryDelays {
            do {
                return try await operation()
            } catch PastePinboardMigrationError.serverUnavailable {
                try await Task.sleep(for: delay)
            }
        }
        return try await operation()
    }

    func initializeSession(using connection: PasteMCPConnection) async throws -> String? {
        let initialize = try await request(
            method: "initialize",
            params: [
                "protocolVersion": PasteMCPProtocol.version,
                "capabilities": [:],
                "clientInfo": [
                    "name": "DisplayPilot Paste Migration",
                    "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
                ]
            ],
            connection: connection,
            sessionIdentifier: nil
        )
        var sessionIdentifier = initialize.sessionIdentifier
        try PasteMCPResponseParser.validate(initialize.data)
        let initialized = try await transport.send(
            try encodedNotification(method: "notifications/initialized"),
            to: connection,
            sessionIdentifier: sessionIdentifier
        )
        if sessionIdentifier == nil { sessionIdentifier = initialized.sessionIdentifier }
        return sessionIdentifier
    }

    func request(
        method: String,
        params: [String: Any],
        connection: PasteMCPConnection,
        sessionIdentifier: String?
    ) async throws -> PasteMCPHTTPResponse {
        let identifier = nextRequestIdentifier
        nextRequestIdentifier += 1
        let body = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0",
            "id": identifier,
            "method": method,
            "params": params
        ])
        return try await transport.send(body, to: connection, sessionIdentifier: sessionIdentifier)
    }

    private func encodedNotification(method: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "method": method])
    }
}
