import Foundation

extension MenuBarAXService {
    func groupReplicatedCandidates(
        _ candidates: [Candidate]
    ) -> (descriptors: [MenuBarItemDescriptor], runtimeElements: [String: [RuntimeElement]]) {
        let buckets = Dictionary(grouping: candidates) { candidate in
            "\(candidate.ownerBundleIdentifier.lowercased())|\(candidate.semanticKey)"
        }
        var descriptors: [MenuBarItemDescriptor] = []
        var runtimeElements: [String: [RuntimeElement]] = [:]

        for (_, bucket) in buckets {
            let byDisplay = Dictionary(grouping: bucket, by: \.displayID)
            let instanceCount = byDisplay.values.map(\.count).max() ?? 0
            for occurrence in 0..<instanceCount {
                let replicas = byDisplay.values.compactMap { displayCandidates in
                    displayCandidates.sorted { $0.frame.minX < $1.frame.minX }.element(at: occurrence)
                }
                guard let representative = replicas.first else {
                    continue
                }
                let id = Self.stableID(
                    bundleIdentifier: representative.ownerBundleIdentifier,
                    semanticKey: representative.semanticKey,
                    occurrence: occurrence
                )
                let frames = replicas.map {
                    MenuBarItemFrame(displayID: $0.displayID, quartzFrame: CodableRect($0.frame))
                }
                descriptors.append(MenuBarItemDescriptor(
                    id: id,
                    ownerBundleIdentifier: representative.ownerBundleIdentifier,
                    ownerName: representative.ownerName,
                    title: representative.title,
                    accessibilityIdentifier: representative.accessibilityIdentifier,
                    applicationURL: representative.applicationURL,
                    frames: frames,
                    isSystemItem: representative.isSystemItem
                ))
                runtimeElements[id] = replicas.map {
                    RuntimeElement(element: $0.element, frame: $0.frame, displayID: $0.displayID)
                }
            }
        }
        return (descriptors, runtimeElements)
    }
}

extension Array {
    func element(at index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
