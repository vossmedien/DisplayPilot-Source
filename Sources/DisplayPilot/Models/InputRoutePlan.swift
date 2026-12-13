import Foundation

enum InputRoutePlanState: String, Codable, Equatable, Sendable {
    case ready
    case incomplete
    case unavailable

    var title: String {
        switch self {
        case .ready:
            L10n.string("input.routePlan.ready", "Bereit")
        case .incomplete:
            L10n.string("input.routePlan.incomplete", "Unvollständig")
        case .unavailable:
            L10n.string("input.routePlan.unavailable", "Nicht verfügbar")
        }
    }
}

struct InputRoutePlan: Identifiable, Equatable, Sendable {
    let profileID: String
    let profileTitle: String
    let state: InputRoutePlanState
    let steps: [InputRouteStep]

    var id: String { profileID }

    var readyStepCount: Int {
        steps.filter { $0.state == .ready }.count
    }

    var summary: String {
        switch state {
        case .ready:
            return L10n.format(
                "input.routePlan.readySummary",
                "%d Monitor(e) können geschaltet werden.",
                readyStepCount
            )
        case .incomplete:
            return L10n.format(
                "input.routePlan.incompleteSummary",
                "%d von %d Monitor(en) sind schaltbar.",
                readyStepCount,
                steps.count
            )
        case .unavailable:
            return L10n.string(
                "input.routePlan.unavailableSummary",
                "Keine aktuell verbundenen inputfähigen Monitore."
            )
        }
    }
}

struct InputRouteStep: Identifiable, Equatable, Sendable {
    let deviceID: String
    let displayName: String
    let backendTitle: String
    let sourceID: String?
    let sourceTitle: String?
    let state: InputRoutePlanState

    var id: String { deviceID }

    var detail: String {
        switch state {
        case .ready:
            return L10n.format(
                "input.routePlan.step.ready",
                "%@ über %@",
                sourceTitle ?? "",
                backendTitle
            )
        case .incomplete:
            return L10n.string(
                "input.routePlan.step.incomplete",
                "Kein gültiger Input für diesen Monitor gespeichert."
            )
        case .unavailable:
            return L10n.string(
                "input.routePlan.step.unavailable",
                "Monitor ist aktuell nicht verbunden."
            )
        }
    }
}
