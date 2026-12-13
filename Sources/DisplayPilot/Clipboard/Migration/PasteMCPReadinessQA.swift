import Foundation

struct PasteMCPReadinessQAReport: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        case ready
        case unavailable
    }

    var status: Status
    var pinboardCount: Int
    var declaredMembershipCount: Int
    var discoveredMembershipCount: Int
    var historyProbeCount: Int
    var historyAcceptedCount: Int
    var historyRejectedCount: Int
    var errorCode: String?
}

protocol PasteMCPReadinessDiscovering: PastePinboardDiscovering, PasteHistoryDiscovering {}

extension PasteMCPPinboardClient: PasteMCPReadinessDiscovering {}

struct PasteMCPReadinessQAService: Sendable {
    private let connectionStore: any PasteMCPConnectionStoring
    private let client: any PasteMCPReadinessDiscovering
    private let now: @Sendable () -> Date

    init(
        connectionStore: any PasteMCPConnectionStoring = PasteMCPKeychainConnectionStore(),
        client: any PasteMCPReadinessDiscovering = PasteMCPPinboardClient(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.connectionStore = connectionStore
        self.client = client
        self.now = now
    }

    func run() async -> PasteMCPReadinessQAReport {
        do {
            guard let connection = try await connectionStore.load() else {
                return unavailable("connection_missing")
            }
            let pinboards = try await client.pinboards(using: connection)
            let contents = try await client.pinboardContents(in: pinboards, using: connection)
            let probeEnd = now()
            let history = try await client.history(
                using: connection,
                request: PasteHistoryImportRequest(
                    startDate: probeEnd.addingTimeInterval(-60),
                    endDate: probeEnd,
                    maximumItemCount: 100
                )
            )
            let filtered = try ClipboardHistoricalImportPolicy(
                localDevice: LocalDeviceIdentity(identifier: "paste-mcp-qa", name: "Paste MCP QA"),
                now: { probeEnd }
            ).acceptedEntries(
                from: history.entries,
                settings: ClipboardSettings(
                    isEnabled: true,
                    hasAcceptedPrivacyDisclosure: true,
                    retention: .forever
                )
            )
            return PasteMCPReadinessQAReport(
                status: .ready,
                pinboardCount: pinboards.count,
                declaredMembershipCount: pinboards.reduce(0) { $0 + $1.itemCount },
                discoveredMembershipCount: contents.discoveredMembershipCount,
                historyProbeCount: history.entries.count,
                historyAcceptedCount: filtered.entries.count,
                historyRejectedCount: filtered.rejectedCount,
                errorCode: nil
            )
        } catch let error as PastePinboardMigrationError {
            return unavailable(error.qaCode)
        } catch {
            return unavailable("unexpected_error")
        }
    }

    private func unavailable(_ code: String) -> PasteMCPReadinessQAReport {
        PasteMCPReadinessQAReport(
            status: .unavailable,
            pinboardCount: 0,
            declaredMembershipCount: 0,
            discoveredMembershipCount: 0,
            historyProbeCount: 0,
            historyAcceptedCount: 0,
            historyRejectedCount: 0,
            errorCode: code
        )
    }
}

private extension PastePinboardMigrationError {
    var qaCode: String {
        switch self {
        case .invalidConnection: "invalid_connection"
        case .connectionMissing: "connection_missing"
        case .unauthorized: "unauthorized"
        case .serverUnavailable: "server_unavailable"
        case .invalidResponse: "invalid_response"
        case .pinboardToolUnavailable: "pinboard_tool_unavailable"
        case .pinboardContentToolUnavailable: "pinboard_content_tool_unavailable"
        case .historyToolUnavailable: "history_tool_unavailable"
        case .invalidDateRange: "invalid_date_range"
        case .historyNotPreviewed: "history_not_previewed"
        case .clipboardDisabled: "clipboard_disabled"
        case .libraryBusy: "library_busy"
        }
    }
}
