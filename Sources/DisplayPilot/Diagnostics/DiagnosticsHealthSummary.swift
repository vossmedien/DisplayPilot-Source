import Foundation

struct DiagnosticsHealthSummary: Codable, Equatable, Sendable {
    let processLifetimeOnly: Bool
    let counters: [String: UInt64]
    var inputEvents: InputEventDiagnosticsSnapshot? = nil

    init(snapshot: LocalHealthMetricsSnapshot) {
        processLifetimeOnly = true
        counters = Dictionary(uniqueKeysWithValues: snapshot.counters.map {
            ($0.key.rawValue, $0.value)
        })
        inputEvents = snapshot.inputEvents
    }
}
