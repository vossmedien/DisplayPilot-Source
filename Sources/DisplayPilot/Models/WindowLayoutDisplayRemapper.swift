import Foundation

/// macOS can hand the same monitor a new display UUID (other port, adapter,
/// re-enable). Saved window layouts keep the old UUID, so restore resolves it
/// to a current display before falling back to the main screen.
enum WindowLayoutDisplayRemapper {
    struct CurrentDisplay: Equatable, Sendable {
        let persistentID: String
        let hardwareIdentity: DisplayHardwareIdentity?
        let width: Double
        let height: Double
    }

    /// Tolerance for matching by aspect ratio, which survives scaling changes.
    static let aspectRatioTolerance = 0.03

    /// Returns saved display ID → current display ID, in this order: exact
    /// UUID, remembered hardware identity, then a unique aspect ratio.
    static func mapping(
        savedDisplayIDs: Set<String>,
        current: [CurrentDisplay],
        remembered: [RememberedDisplayLayout]
    ) -> [String: String] {
        var result: [String: String] = [:]
        var available = current
        for savedID in savedDisplayIDs where current.contains(where: { $0.persistentID == savedID }) {
            result[savedID] = savedID
            available.removeAll { $0.persistentID == savedID }
        }

        let placements = placementsByKey(remembered)
        var unresolved = savedDisplayIDs.subtracting(result.keys).sorted()

        unresolved.removeAll { savedID in
            guard let identity = placements[savedID]?.hardwareIdentity,
                  let match = uniqueMatch(in: available, where: { matches(identity, $0.hardwareIdentity) })
            else { return false }
            result[savedID] = match.persistentID
            available.removeAll { $0.persistentID == match.persistentID }
            return true
        }

        for savedID in unresolved {
            guard let placement = placements[savedID],
                  let width = placement.width, let height = placement.height, height > 0,
                  let match = uniqueMatch(in: available, where: {
                      $0.height > 0 && abs($0.width / $0.height - Double(width) / Double(height))
                          <= aspectRatioTolerance * Double(width) / Double(height)
                  })
            else { continue }
            result[savedID] = match.persistentID
            available.removeAll { $0.persistentID == match.persistentID }
        }
        return result
    }

    private static func placementsByKey(_ layouts: [RememberedDisplayLayout]) -> [String: RememberedDisplayPlacement] {
        var result: [String: RememberedDisplayPlacement] = [:]
        // Newest first, and a placement with hardware identity beats one without.
        for layout in layouts.sorted(by: { $0.capturedAt > $1.capturedAt }) {
            for placement in layout.displays {
                if let existing = result[placement.displayKey], existing.hardwareIdentity != nil
                    || placement.hardwareIdentity == nil { continue }
                result[placement.displayKey] = placement
            }
        }
        return result
    }

    private static func matches(_ saved: DisplayHardwareIdentity, _ current: DisplayHardwareIdentity?) -> Bool {
        guard let current, saved.vendorID == current.vendorID, saved.productID == current.productID else {
            return false
        }
        guard let savedSerial = saved.serialNumber, let currentSerial = current.serialNumber else { return true }
        return savedSerial == currentSerial
    }

    private static func uniqueMatch(
        in displays: [CurrentDisplay],
        where predicate: (CurrentDisplay) -> Bool
    ) -> CurrentDisplay? {
        let matches = displays.filter(predicate)
        return matches.count == 1 ? matches[0] : nil
    }
}
