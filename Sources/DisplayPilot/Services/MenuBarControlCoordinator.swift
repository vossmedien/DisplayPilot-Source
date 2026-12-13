import AppKit
import Foundation

@MainActor
final class MenuBarControlCoordinator {
    private weak var statusBarController: StatusBarController?
    private let store: MenuBarControlStore
    private let hiddenSectionController: MenuBarHiddenSectionController
    private let shelfController: MenuBarShelfController
    private let moveService: MenuBarItemMoving
    private var moveTask: Task<Void, Never>?
    private var activationTask: Task<Void, Never>?
    private var isStarted = false

    init(
        statusBarController: StatusBarController,
        store: MenuBarControlStore,
        moveService: MenuBarItemMoving = MenuBarItemMoveService()
    ) {
        self.statusBarController = statusBarController
        self.store = store
        self.hiddenSectionController = MenuBarHiddenSectionController(statusBarController: statusBarController)
        self.shelfController = MenuBarShelfController(store: store)
        self.moveService = moveService
    }

    func start() {
        guard !isStarted, store.hasRuntimeAccess else { return }
        isStarted = true
        statusBarController?.onManagedSectionToggleRequested = { [weak hiddenSectionController = self.hiddenSectionController] in
            hiddenSectionController?.toggle()
        }
        store.onRuntimeStateChanged = { [weak self] in
            self?.applyRuntimeState()
        }
        store.onMoveItemRequested = { [weak self] itemID, placement in
            self?.move(itemID: itemID, placement: placement)
        }
        store.onActivateItemRequested = { [weak self] itemID in
            self?.activate(itemID: itemID)
        }
        store.onManagedExpansionRequested = { [weak self] expanded in
            expanded ? self?.hiddenSectionController.expand() : self?.hiddenSectionController.collapse()
        }
        hiddenSectionController.onExpansionChanged = { [weak store] expanded in
            store?.setManagedSectionExpanded(expanded)
        }
        shelfController.start()
        store.start()
    }

    func stop() {
        stop(suspendsStore: true)
    }

    private func stop(suspendsStore: Bool) {
        guard isStarted else { return }
        isStarted = false
        moveTask?.cancel()
        moveTask = nil
        activationTask?.cancel()
        activationTask = nil
        if suspendsStore { store.suspendForRuntimeAccess() }
        shelfController.stop()
        hiddenSectionController.stop()
        hiddenSectionController.onExpansionChanged = nil
        statusBarController?.onManagedSectionToggleRequested = nil
        store.onRuntimeStateChanged = nil
        store.onMoveItemRequested = nil
        store.onActivateItemRequested = nil
        store.onManagedExpansionRequested = nil
    }

    func beginSessionSecuritySuspension() {
        store.beginSessionSecuritySuspension()
        stop(suspendsStore: false)
    }

    func resumeAfterSessionSecurity(allowingRuntime: Bool) {
        store.resumeAfterSessionSecurity()
        guard allowingRuntime, store.configuration.isEnabled else {
            stop()
            return
        }
        start()
    }

    private func applyRuntimeState() {
        hiddenSectionController.apply(
            store.configuration,
            hasDiscoveredManagedItems: store.hasDiscoveredManagedItems
        )
        shelfController.refresh()
    }

    private func move(itemID: String, placement: MenuBarItemPlacement) {
        moveTask?.cancel()
        moveTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            guard self.store.configuration.isEnabled,
                  self.store.hasRuntimeAccess,
                  self.store.configuration.usesManagedHiddenSection,
                  self.store.items.contains(where: { $0.id == itemID })
            else {
                self.store.setRuntimeError(MenuBarControlError.managedSectionUnavailable)
                return
            }

            self.hiddenSectionController.expand()
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled, self.store.hasRuntimeAccess else { return }
            self.store.refresh()
            guard let item = self.store.items.first(where: { $0.id == itemID }),
                  let sourceFrame = self.preferredFrame(for: item),
                  let target = placement == .system
                    ? self.hiddenSectionController.targetPointRightOfControl()
                    : self.hiddenSectionController.targetPointLeftOfSeparator()
            else {
                self.store.setRuntimeError(MenuBarControlError.itemNotFound)
                return
            }

            let source = CGPoint(x: sourceFrame.midX, y: sourceFrame.midY)
            let alreadyPositioned = placement == .system
                ? source.x >= target.x - 4
                : source.x <= target.x + 4
            guard !alreadyPositioned else {
                self.hiddenSectionController.expandTemporarily(minimumDelay: 1)
                return
            }

            do {
                try await self.moveService.moveItem(from: source, to: target)
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled, self.store.hasRuntimeAccess else { return }
                self.store.refresh()
                self.hiddenSectionController.expandTemporarily(minimumDelay: 1)
            } catch {
                self.store.setRuntimeError(error)
            }
        }
    }

    private func activate(itemID: String) {
        activationTask?.cancel()
        activationTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            guard self.store.hasRuntimeAccess else { return }
            let placement = self.store.rule(for: itemID).placement
            if placement != .system, self.store.configuration.usesManagedHiddenSection {
                self.hiddenSectionController.expandTemporarily(minimumDelay: 4)
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled, self.store.hasRuntimeAccess else { return }
            }
            do {
                try self.store.activateDirectly(itemID: itemID)
            } catch {
                self.store.setRuntimeError(error)
            }
        }
    }

    private func preferredFrame(for item: MenuBarItemDescriptor) -> CGRect? {
        let targetDisplayID = NSScreen.main?.displayPilotPersistentID
        return item.frames.first(where: { $0.displayID == targetDisplayID })?.quartzFrame.cgRect
            ?? item.frames.first?.quartzFrame.cgRect
    }
}
