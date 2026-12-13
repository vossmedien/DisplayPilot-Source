import Foundation

/// Window-local navigation state. Search text never enters settings or diagnostics.
struct FeatureCenterPresentation {
    var query = ""
    var category: DisplayPilotFeatureCategory?
    var status = FeatureCenterStatusFilter.all
    var expandedIDs: Set<DisplayPilotFeatureID> = []
    var scrollTargetID: String?
    private(set) var searchFocusRequest = 0
    private(set) var searchRevealRequest = 0

    mutating func focusSearch() {
        searchFocusRequest &+= 1
        revealSearch()
    }

    mutating func revealSearch() {
        scrollTargetID = nil
        searchRevealRequest &+= 1
    }

    mutating func resetFilters() {
        query = ""
        category = nil
        status = .all
        focusSearch()
    }
}

enum FeatureCenterStatusFilter: String, CaseIterable, Identifiable {
    case all, enabled, disabled, running, blocked

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: L10n.string("feature.filter.all", "Alle")
        case .enabled: L10n.string("feature.filter.enabled", "Eingeschaltet")
        case .disabled: L10n.string("feature.filter.disabled", "Ausgeschaltet")
        case .running: L10n.string("feature.filter.running", "Läuft gerade")
        case .blocked: L10n.string("feature.filter.blocked", "Blockiert")
        }
    }

    func includes(isEnabled: Bool, runtime: DisplayPilotFeatureRuntimeDisplayState) -> Bool {
        switch self {
        case .all: true
        case .enabled: isEnabled
        case .disabled: !isEnabled
        case .running: runtime == .active || runtime == .background
        case .blocked: runtime == .blocked
        }
    }
}
