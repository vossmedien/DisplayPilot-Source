import AppKit
import Combine

/// Owns one passive strip per unfocused, on-screen stack. The active stack
/// keeps the coordinator's primary strip with live drag tracking; these
/// strips only mirror their stack and route tab actions back to the store.
@MainActor
final class WindowTabStripPassivePanels {
    let store: WindowTabGroupStore
    let onOpenSettings: () -> Void
    private(set) var controllersByGroupID: [String: WindowTabStripPanelController] = [:]
    private var cancellable: AnyCancellable?

    init(store: WindowTabGroupStore, onOpenSettings: @escaping () -> Void = {}) {
        self.store = store
        self.onOpenSettings = onOpenSettings
    }

    func start() {
        guard cancellable == nil else { return }
        // @Published delivers the new value before the property is stored,
        // so the emitted list is applied directly instead of re-reading it.
        cancellable = store.$passivePresentations
            .removeDuplicates()
            .sink { [weak self] presentations in
                self?.reconcile(presentations)
            }
    }

    func stop() {
        cancellable?.cancel()
        cancellable = nil
        reconcile([])
    }

    func refreshAll() {
        controllersByGroupID.values.forEach { $0.refresh() }
    }

    func containsInteractiveSurface(at point: CGPoint) -> Bool {
        controllersByGroupID.values.contains { $0.containsInteractiveSurface(at: point) }
    }

    /// Dropping a window on a passive strip joins that stack.
    func mergeDestination(at point: CGPoint) -> WindowActionTarget? {
        controllersByGroupID.values
            .first { $0.containsInteractiveSurface(at: point) }?
            .passivePresentation?
            .selectedTarget
    }

    private func reconcile(_ presentations: [WindowTabGroupPresentation]) {
        let visibleIDs = Set(presentations.map(\.groupID))
        for (groupID, controller) in controllersByGroupID where !visibleIDs.contains(groupID) {
            controller.stop()
            controllersByGroupID.removeValue(forKey: groupID)
        }
        for presentation in presentations {
            let controller = controllersByGroupID[presentation.groupID] ?? {
                let controller = WindowTabStripPanelController(
                    store: store,
                    onOpenSettings: onOpenSettings,
                    passiveGroupID: presentation.groupID
                )
                controllersByGroupID[presentation.groupID] = controller
                return controller
            }()
            controller.applyPassive(presentation)
        }
    }
}
