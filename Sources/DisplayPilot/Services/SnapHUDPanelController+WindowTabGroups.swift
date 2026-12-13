import Foundation

extension SnapHUDPanelController {
    func makeWindowTabGroupContext(for target: WindowActionTarget) -> WindowTabGroupHUDContext {
        WindowTabGroupHUDContext(
            state: windowTabGroupStore.hudState(for: target),
            perform: { [weak self] action in
                self?.performWindowTabGroupAction(action, target: target)
            }
        )
    }

    private func performWindowTabGroupAction(
        _ action: WindowTabGroupHUDAction,
        target: WindowActionTarget
    ) {
        let group = windowTabGroupStore.hudState(for: target).containingGroup
        switch action {
        case .begin:
            windowTabGroupStore.beginGroup(with: target)
        case .completePending:
            windowTabGroupStore.completePendingGroup(with: target)
        case .cancelPending:
            windowTabGroupStore.cancelPendingGroup()
        case .addToGroup(let groupID):
            windowTabGroupStore.add(target, toGroup: groupID)
        case .selectMember(let groupID, let memberID):
            windowTabGroupStore.select(groupID: groupID, memberID: memberID)
        case .previous:
            if let group { windowTabGroupStore.selectRelative(groupID: group.id, offset: -1) }
        case .next:
            if let group { windowTabGroupStore.selectRelative(groupID: group.id, offset: 1) }
        case .detach:
            windowTabGroupStore.detach(target)
        }
        hide()
    }
}
