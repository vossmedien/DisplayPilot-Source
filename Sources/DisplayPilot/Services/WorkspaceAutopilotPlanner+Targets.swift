import Foundation

extension WorkspaceAutopilotPlanner {
    func uniquelyIdentified(_ steps: [WorkspaceAutopilotStep]) -> [WorkspaceAutopilotStep] {
        var occurrenceByID: [String: Int] = [:]
        return steps.map { step in
            let occurrence = occurrenceByID[step.id, default: 0]
            occurrenceByID[step.id] = occurrence + 1
            guard occurrence > 0 else { return step }
            var value = step
            value.id = "\(step.id)#\(occurrence + 1)"
            value.diagnosticDetails.removeAll { $0.hasPrefix("stepID=") }
            value.diagnosticDetails.insert("stepID=\(value.id)", at: 0)
            return value
        }
    }

    func launchStep(_ item: WorkspaceLaunchItem) -> WorkspaceAutopilotStep {
        let availability: WorkspaceAutopilotAvailability
        if !item.isSafeSceneTarget {
            availability = .unavailable(L10n.string(
                "workspace.scene.unsafeTarget",
                "Dieses Ziel ist in Szenen aus Sicherheitsgründen nicht erlaubt."
            ))
        } else {
            availability = launchAvailability(item)
        }
        let title = item.title.isEmpty ? item.kind.title : item.title
        return step(
            "launch:\(item.id)",
            L10n.format("workspace.scene.step.open", "Öffnen: %@", title),
            L10n.format(
                "workspace.scene.explain.open",
                "Öffnet %@ über die offizielle macOS-Zuordnung.",
                item.kind.title
            ),
            "arrow.up.forward.app",
            .launch(item),
            availability,
            diagnostics: ["operation=launch", "targetKind=\(item.kind.rawValue)"]
        )
    }

    func launchAvailability(_ item: WorkspaceLaunchItem) -> WorkspaceAutopilotAvailability {
        switch item.kind {
        case .application:
            return applicationURL(item.target) == nil ? .unavailable(missingCapability) : .available
        case .file, .folder:
            let path = NSString(string: item.target).expandingTildeInPath
            let exists = fileManager.fileExists(atPath: path)
            let appExists = item.preferredApplicationBundleIdentifier.map { applicationURL($0) != nil } ?? true
            return exists && appExists ? .available : .unavailable(missingCapability)
        case .url:
            return URL(string: item.target)?.scheme == nil ? .unavailable(missingCapability) : .available
        }
    }

    func applicationActionStep(_ action: WorkspaceApplicationAction) -> WorkspaceAutopilotStep {
        let installed = applicationURL(action.bundleIdentifier) != nil
        let risk: WorkspaceAutopilotRisk = action.kind == .safelyQuit ? .dangerous : .attention
        let explanation = action.kind == .safelyQuit
            ? L10n.string(
                "workspace.scene.explain.safeQuit",
                "Beendet die App nur nach erneuter Prüfung auf ungespeicherte Dokumente."
            )
            : L10n.string(
                "workspace.scene.explain.hide",
                "Blendet die laufende App aus, ohne Dokumente zu schließen."
            )
        return step(
            "app:\(action.id)",
            "\(action.kind.title): \(action.displayName)",
            explanation,
            action.kind == .safelyQuit ? "xmark.app" : "eye.slash",
            .appAction(action),
            installed ? .available : .unavailable(missingCapability),
            risk: risk,
            diagnostics: ["operation=appAction", "action=\(action.kind.rawValue)"]
        )
    }
}
