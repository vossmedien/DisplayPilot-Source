import Foundation

extension PasteMCPPinboardClient {
    func history(
        using connection: PasteMCPConnection,
        request historyRequest: PasteHistoryImportRequest
    ) async throws -> PasteHistoryDiscoveryResult {
        let sessionIdentifier = try await initializeSession(using: connection)
        let toolsResponse = try await request(
            method: "tools/list",
            params: [:],
            connection: connection,
            sessionIdentifier: sessionIdentifier
        )
        let tools = try PasteMCPHistoryToolSelector.select(in: toolsResponse.data)
        let search = try await searchHistory(
            request: historyRequest,
            tools: tools,
            connection: connection,
            sessionIdentifier: sessionIdentifier
        )
        let hydration = try await hydrateHistory(
            search.items,
            tools: tools,
            connection: connection,
            sessionIdentifier: sessionIdentifier
        )
        return PasteHistoryDiscoveryResult(
            entries: hydration.entries.sorted(by: newestEntryFirst),
            malformedCount: search.malformedCount + hydration.failedCount,
            outOfRangeCount: search.outOfRangeCount,
            protectedCount: 0,
            isTruncated: search.isTruncated
        )
    }

    private func searchHistory(
        request historyRequest: PasteHistoryImportRequest,
        tools: PasteMCPHistoryToolSelection,
        connection: PasteMCPConnection,
        sessionIdentifier: String?
    ) async throws -> HistorySearchResult {
        var segments = [HistorySearchSegment(
            startDate: historyRequest.startDate,
            endDate: historyRequest.endDate,
            depth: 0
        )]
        var items: [PasteMCPHistorySearchItem] = []
        var identifiers: Set<String> = []
        var malformedCount = 0
        var outOfRangeCount = 0
        var requestCount = 0
        var isTruncated = false

        while items.count < historyRequest.maximumItemCount, let segment = segments.popLast() {
            try Task.checkCancellation()
            guard requestCount < maximumSearchRequestCount else {
                isTruncated = true
                break
            }
            requestCount += 1
            let response = try await request(
                method: "tools/call",
                params: [
                    "name": tools.searchToolName,
                    "arguments": tools.searchArguments(startDate: segment.startDate, endDate: segment.endDate)
                ],
                connection: connection,
                sessionIdentifier: sessionIdentifier
            )
            let page = try PasteMCPHistoryResponseParser.searchPage(
                in: response.data,
                startDate: segment.startDate,
                endDate: segment.endDate
            )
            if page.hasMore, let split = segment.split() {
                segments.append(split.older)
                segments.append(split.newer)
                continue
            }
            malformedCount += page.malformedCount
            outOfRangeCount += page.outOfRangeCount
            for item in page.items where identifiers.insert(item.id).inserted { items.append(item) }
            if page.hasMore { isTruncated = true }
        }

        if !segments.isEmpty || items.count > historyRequest.maximumItemCount { isTruncated = true }
        return HistorySearchResult(
            items: Array(items.sorted(by: newestSearchItemFirst).prefix(historyRequest.maximumItemCount)),
            malformedCount: malformedCount,
            outOfRangeCount: outOfRangeCount,
            isTruncated: isTruncated
        )
    }

    func hydrateHistory(
        _ summaries: [PasteMCPHistorySearchItem],
        tools: PasteMCPHistoryToolSelection,
        connection: PasteMCPConnection,
        sessionIdentifier: String?
    ) async throws -> HistoryHydrationResult {
        guard !summaries.isEmpty else { return HistoryHydrationResult(entries: [], failedCount: 0) }
        var nextIndex = 0
        var results: [HistoryHydrationItem] = []
        var terminalError: PastePinboardMigrationError?
        await withTaskGroup(of: HistoryHydrationItem.self) { group in
            for _ in 0..<min(detailConcurrency, summaries.count) {
                enqueueHydration(
                    index: nextIndex,
                    summaries: summaries,
                    tools: tools,
                    connection: connection,
                    sessionIdentifier: sessionIdentifier,
                    group: &group
                )
                nextIndex += 1
            }
            while let result = await group.next() {
                results.append(result)
                if let error = result.error, error.abortsPasteDetailHydration {
                    terminalError = error
                    group.cancelAll()
                    break
                }
                if nextIndex < summaries.count {
                    enqueueHydration(
                        index: nextIndex,
                        summaries: summaries,
                        tools: tools,
                        connection: connection,
                        sessionIdentifier: sessionIdentifier,
                        group: &group
                    )
                    nextIndex += 1
                }
            }
        }
        if let terminalError { throw terminalError }
        let entries = results.compactMap(\.entry)
        if entries.isEmpty, let error = results.compactMap(\.error).first { throw error }
        return HistoryHydrationResult(
            entries: results.sorted { $0.index < $1.index }.compactMap(\.entry),
            failedCount: results.count - entries.count
        )
    }

    private func enqueueHydration(
        index: Int,
        summaries: [PasteMCPHistorySearchItem],
        tools: PasteMCPHistoryToolSelection,
        connection: PasteMCPConnection,
        sessionIdentifier: String?,
        group: inout TaskGroup<HistoryHydrationItem>
    ) {
        group.addTask { [self] in
            await hydrateHistoryItem(
                summaries[index],
                index: index,
                tools: tools,
                connection: connection,
                sessionIdentifier: sessionIdentifier
            )
        }
    }

    private func hydrateHistoryItem(
        _ summary: PasteMCPHistorySearchItem,
        index: Int,
        tools: PasteMCPHistoryToolSelection,
        connection: PasteMCPConnection,
        sessionIdentifier: String?
    ) async -> HistoryHydrationItem {
        do {
            try Task.checkCancellation()
            let response = try await request(
                method: "tools/call",
                params: [
                    "name": tools.readToolName,
                    "arguments": tools.readArguments(itemIdentifier: summary.id)
                ],
                connection: connection,
                sessionIdentifier: sessionIdentifier
            )
            return HistoryHydrationItem(
                index: index,
                entry: try PasteMCPHistoryResponseParser.entry(in: response.data, summary: summary),
                error: nil
            )
        } catch let error as PastePinboardMigrationError {
            return HistoryHydrationItem(index: index, entry: nil, error: error)
        } catch {
            return HistoryHydrationItem(index: index, entry: nil, error: .invalidResponse)
        }
    }

    func newestSearchItemFirst(
        _ lhs: PasteMCPHistorySearchItem,
        _ rhs: PasteMCPHistorySearchItem
    ) -> Bool {
        lhs.occurredAt == rhs.occurredAt ? lhs.id < rhs.id : lhs.occurredAt > rhs.occurredAt
    }

    func newestEntryFirst(
        _ lhs: PasteHistoryEntryDescriptor,
        _ rhs: PasteHistoryEntryDescriptor
    ) -> Bool {
        lhs.occurredAt == rhs.occurredAt ? lhs.id < rhs.id : lhs.occurredAt > rhs.occurredAt
    }

}

private extension PastePinboardMigrationError {
    var abortsPasteDetailHydration: Bool {
        switch self {
        case .serverUnavailable, .unauthorized, .invalidConnection, .connectionMissing:
            true
        case .invalidResponse, .pinboardToolUnavailable, .pinboardContentToolUnavailable,
             .historyToolUnavailable, .invalidDateRange, .historyNotPreviewed,
             .clipboardDisabled, .libraryBusy:
            false
        }
    }
}
