import Foundation

extension PasteMCPPinboardClient {
    func pinboardContents(
        in pinboards: [PastePinboardDescriptor],
        using connection: PasteMCPConnection
    ) async throws -> PastePinboardContentDiscoveryResult {
        try await withServerReadinessRetry {
            try await self.loadPinboardContents(in: pinboards, using: connection)
        }
    }

    private func loadPinboardContents(
        in pinboards: [PastePinboardDescriptor],
        using connection: PasteMCPConnection
    ) async throws -> PastePinboardContentDiscoveryResult {
        let sessionIdentifier = try await initializeSession(using: connection)
        let toolsResponse = try await request(
            method: "tools/list",
            params: [:],
            connection: connection,
            sessionIdentifier: sessionIdentifier
        )
        let tools = try PasteMCPHistoryToolSelector.selectForPinboardContents(in: toolsResponse.data)
        let fallbackDate = now()
        var summariesByID: [String: PasteMCPHistorySearchItem] = [:]
        var expectedMembershipCount = 0
        var discoveredMembershipCount = 0
        var malformedCount = 0
        var truncatedPinboardCount = 0

        for pinboard in pinboards.sorted(by: { $0.sourceOrder < $1.sourceOrder }) {
            try Task.checkCancellation()
            expectedMembershipCount += pinboard.itemCount
            guard let sourceIdentifier = pinboard.sourceIdentifier else {
                if pinboard.itemCount > 0 { truncatedPinboardCount += 1 }
                continue
            }
            let response = try await request(
                method: "tools/call",
                params: [
                    "name": tools.searchToolName,
                    "arguments": try tools.pinboardSearchArguments(pinboardIdentifier: sourceIdentifier)
                ],
                connection: connection,
                sessionIdentifier: sessionIdentifier
            )
            let page = try PasteMCPHistoryResponseParser.pinboardSearchPage(
                in: response.data,
                sourcePinboardIdentifier: sourceIdentifier,
                fallbackDate: fallbackDate
            )
            malformedCount += page.malformedCount
            discoveredMembershipCount += page.items.count
            if page.hasMore || pinboard.itemCount > page.items.count {
                truncatedPinboardCount += 1
            }
            for summary in page.items {
                summariesByID[summary.id] = merged(summariesByID[summary.id], with: summary)
            }
        }

        let summaries = summariesByID.values.sorted(by: newestSearchItemFirst)
        let hydration = try await hydrateHistory(
            summaries,
            tools: tools,
            connection: connection,
            sessionIdentifier: sessionIdentifier
        )
        return PastePinboardContentDiscoveryResult(
            entries: hydration.entries.sorted(by: newestEntryFirst),
            expectedMembershipCount: expectedMembershipCount,
            discoveredMembershipCount: discoveredMembershipCount,
            malformedCount: malformedCount,
            failedItemCount: hydration.failedCount,
            truncatedPinboardCount: truncatedPinboardCount
        )
    }

    private func merged(
        _ existing: PasteMCPHistorySearchItem?,
        with incoming: PasteMCPHistorySearchItem
    ) -> PasteMCPHistorySearchItem {
        guard var existing else { return incoming }
        let memberships = existing.sourcePinboardIdentifiers.union(incoming.sourcePinboardIdentifiers)
        if incoming.hasSourceTimestamp, !existing.hasSourceTimestamp {
            var preferred = incoming
            preferred.sourcePinboardIdentifiers = memberships
            return preferred
        }
        existing.sourcePinboardIdentifiers = memberships
        if existing.sourceApplicationName == nil {
            existing.sourceApplicationName = incoming.sourceApplicationName
        }
        if existing.sourceDeviceName == nil {
            existing.sourceDeviceName = incoming.sourceDeviceName
        }
        return existing
    }
}
