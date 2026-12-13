import CoreGraphics
import Foundation

struct RememberedDisplayLayout: Codable, Equatable, Sendable {
    var topologyKey: String
    var capturedAt: Date
    var displays: [RememberedDisplayPlacement]

    init?(snapshot: DisplaySnapshot) {
        guard snapshot.isAllConnectedDisplaysExtended, snapshot.displays.count > 1 else {
            return nil
        }

        self.topologyKey = Self.topologyKey(for: snapshot.displays)
        self.capturedAt = Date()
        self.displays = snapshot.displays.map(RememberedDisplayPlacement.init(connection:))
    }

    static func topologyKey(for displays: [DisplayConnection]) -> String {
        topologyKey(for: displays.map(\.key))
    }

    static func topologyKey(for keys: [String]) -> String {
        keys.sorted().joined(separator: "|")
    }

    func placement(for key: String) -> RememberedDisplayPlacement? {
        displays.first { $0.displayKey == key }
    }

    func filtered(toDisplayKeys displayKeys: Set<String>) -> RememberedDisplayLayout? {
        let placements = displays.filter { displayKeys.contains($0.displayKey) }
        guard placements.count == displayKeys.count else {
            return nil
        }

        return RememberedDisplayLayout(
            topologyKey: Self.topologyKey(for: Array(displayKeys)),
            capturedAt: capturedAt,
            displays: placements
        )
    }

    func hasSameGeometry(as snapshot: DisplaySnapshot) -> Bool {
        guard let remapped = remapped(to: snapshot.displays) else {
            return false
        }

        return snapshot.displays.allSatisfy { connection in
            remapped.placement(for: connection.key)?.origin == RememberedDisplayPoint(connection.frame.origin)
        }
    }

    func remapped(to connections: [DisplayConnection]) -> RememberedDisplayLayout? {
        guard displays.count == connections.count else {
            return nil
        }

        var unmatchedPlacements = displays
        var matchedPlacements: [RememberedDisplayPlacement] = []

        for connection in connections {
            guard let matchIndex = bestMatchIndex(
                for: connection,
                in: unmatchedPlacements
            ) else {
                return nil
            }

            let placement = unmatchedPlacements.remove(at: matchIndex)
            matchedPlacements.append(placement.remapped(to: connection))
        }

        return RememberedDisplayLayout(
            topologyKey: Self.topologyKey(for: connections),
            capturedAt: capturedAt,
            displays: matchedPlacements
        )
    }

    static func bestMatch(
        for connections: [DisplayConnection],
        in rememberedLayouts: [String: RememberedDisplayLayout]
    ) -> RememberedDisplayLayout? {
        let topologyKey = topologyKey(for: connections)
        if let exactLayout = rememberedLayouts[topologyKey],
           let remapped = exactLayout.remapped(to: connections) {
            return remapped
        }

        return rememberedLayouts.values
            .compactMap { $0.remapped(to: connections) }
            .max { $0.capturedAt < $1.capturedAt }
    }

    private func bestMatchIndex(
        for connection: DisplayConnection,
        in placements: [RememberedDisplayPlacement]
    ) -> Int? {
        if let exactIndex = placements.firstIndex(where: { $0.displayKey == connection.key }) {
            return exactIndex
        }

        if let hardwareIdentity = connection.hardwareIdentity,
           let hardwareIndex = placements.firstIndex(where: { $0.hardwareIdentity == hardwareIdentity }) {
            return hardwareIndex
        }

        let legacyCandidates = placements.indices.compactMap { index -> (index: Int, score: Int)? in
            let placement = placements[index]
            guard placement.hardwareIdentity == nil,
                  placement.isBuiltIn == connection.isBuiltIn,
                  let score = placement.legacyMatchScore(for: connection)
            else {
                return nil
            }

            return (index, score)
        }

        return legacyCandidates.max { lhs, rhs in
            if lhs.score == rhs.score {
                return lhs.index > rhs.index
            }
            return lhs.score < rhs.score
        }?.index
    }

    private init(
        topologyKey: String,
        capturedAt: Date,
        displays: [RememberedDisplayPlacement]
    ) {
        self.topologyKey = topologyKey
        self.capturedAt = capturedAt
        self.displays = displays
    }
}
