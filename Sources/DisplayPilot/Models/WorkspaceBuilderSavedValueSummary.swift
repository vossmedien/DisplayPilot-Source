import Foundation

struct WorkspaceBuilderSavedValueSummary: Equatable, Sendable {
    let title: String
    let detail: String?

    init(title: String, detail: String? = nil) {
        self.title = title
        let normalizedDetail = detail?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detail = normalizedDetail?.isEmpty == false ? normalizedDetail : nil
    }

    static var notChanged: WorkspaceBuilderSavedValueSummary {
        WorkspaceBuilderSavedValueSummary(
            title: L10n.string("workspace.builder.notChanged", "Wird nicht geändert")
        )
    }

    static func count(_ count: Int) -> WorkspaceBuilderSavedValueSummary {
        guard count > 0 else {
            return .notChanged
        }

        return WorkspaceBuilderSavedValueSummary(
            title: L10n.format(
                "workspace.summary.count",
                "%d gespeichert",
                count
            )
        )
    }

    static func brightness(
        _ values: [String: Double],
        displayTitle: (String) -> String
    ) -> WorkspaceBuilderSavedValueSummary {
        keyedSummary(values, sortTitle: displayTitle) { displayID, value in
            let percent = Int((min(max(value, 0), 1) * 100).rounded())
            return L10n.format(
                "workspace.builder.saved.brightnessValue",
                "%@: %d %%",
                displayTitle(displayID),
                percent
            )
        }
    }

    static func scaling(
        _ values: [String: String],
        displayTitle: (String) -> String,
        optionTitle: (String, String) -> String?
    ) -> WorkspaceBuilderSavedValueSummary {
        keyedSummary(values, sortTitle: displayTitle) { displayID, optionID in
            let title = optionTitle(displayID, optionID) ??
                L10n.string("workspace.builder.saved.scalingFallback", "Gespeicherte Skalierung")
            return "\(displayTitle(displayID)): \(title)"
        }
    }

    static func power(
        _ values: [String: DisplayPowerCommandState],
        displayTitle: (String) -> String
    ) -> WorkspaceBuilderSavedValueSummary {
        keyedSummary(values, sortTitle: displayTitle) { displayID, state in
            "\(displayTitle(displayID)): \(state.workspaceBuilderTitle)"
        }
    }

    private static func keyedSummary<Value>(
        _ values: [String: Value],
        sortTitle: (String) -> String,
        line: (String, Value) -> String
    ) -> WorkspaceBuilderSavedValueSummary {
        guard !values.isEmpty else {
            return .notChanged
        }

        let sortedKeys = values.keys.sorted {
            sortTitle($0).localizedStandardCompare(sortTitle($1)) == .orderedAscending
        }
        let lines = sortedKeys.compactMap { key -> String? in
            guard let value = values[key] else {
                return nil
            }

            return line(key, value)
        }

        return WorkspaceBuilderSavedValueSummary(
            title: L10n.format(
                "workspace.summary.count",
                "%d gespeichert",
                values.count
            ),
            detail: summarizedDetail(lines)
        )
    }

    private static func summarizedDetail(_ lines: [String], maximumVisibleLines: Int = 3) -> String? {
        guard !lines.isEmpty else {
            return nil
        }

        var visibleLines = Array(lines.prefix(maximumVisibleLines))
        let hiddenCount = lines.count - visibleLines.count
        if hiddenCount > 0 {
            visibleLines.append(L10n.format(
                "workspace.builder.saved.more",
                "und %d weitere",
                hiddenCount
            ))
        }

        return visibleLines.joined(separator: "\n")
    }
}

private extension DisplayPowerCommandState {
    var workspaceBuilderTitle: String {
        switch self {
        case .unknown:
            L10n.string("workspace.builder.saved.power.unknown", "Unbekannt")
        case .on:
            L10n.string("workspace.builder.saved.power.on", "An")
        case .off:
            L10n.string("workspace.builder.saved.power.off", "Aus")
        }
    }
}
