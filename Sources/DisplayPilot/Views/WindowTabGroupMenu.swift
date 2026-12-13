import SwiftUI

struct WindowTabGroupHUDContext {
    let state: WindowTabGroupHUDState
    let perform: (WindowTabGroupHUDAction) -> Void
}

struct WindowTabGroupMenu: View {
    let context: WindowTabGroupHUDContext
    let isDisabled: Bool

    var body: some View {
        Menu {
            if let group = context.state.containingGroup {
                Section(group.displayName) {
                    ForEach(group.members) { member in
                        Button {
                            context.perform(.selectMember(groupID: group.id, memberID: member.id))
                        } label: {
                            Label(member.displayName, systemImage: member.id == group.selectedMemberID
                                ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    Button(L10n.string("windows.tabGroups.previous", "Vorheriger Tab")) {
                        context.perform(.previous)
                    }
                    Button(L10n.string("windows.tabGroups.next", "Nächster Tab")) {
                        context.perform(.next)
                    }
                }
                Button(role: .destructive) {
                    context.perform(.detach)
                } label: {
                    Label(
                        L10n.string("windows.tabGroups.detach", "Aus Fenstergruppe lösen"),
                        systemImage: "rectangle.badge.minus"
                    )
                }
            } else if context.state.hasPendingMember {
                if !context.state.isPendingTarget {
                    Button {
                        context.perform(.completePending)
                    } label: {
                        Label(
                            L10n.format(
                                "windows.tabGroups.complete",
                                "Mit %@ gruppieren",
                                context.state.pendingApplicationName ?? ""
                            ),
                            systemImage: "rectangle.stack.badge.plus"
                        )
                    }
                }
                Button(role: .destructive) {
                    context.perform(.cancelPending)
                } label: {
                    Label(L10n.string("windows.tabGroups.cancel", "Gruppierung abbrechen"), systemImage: "xmark")
                }
            } else {
                Button {
                    context.perform(.begin)
                } label: {
                    Label(
                        L10n.string("windows.tabGroups.begin", "Neue Fenstergruppe beginnen"),
                        systemImage: "rectangle.stack.badge.plus"
                    )
                }
            }

            if !context.state.availableGroups.isEmpty {
                Section(L10n.string("windows.tabGroups.addTo", "Zu Gruppe hinzufügen")) {
                    ForEach(context.state.availableGroups) { group in
                        Button(group.displayName) { context.perform(.addToGroup(group.id)) }
                    }
                }
            }
        } label: {
            Label(L10n.string("windows.tabGroups.menu", "Fenster-Tabs"), systemImage: "rectangle.stack")
                .labelStyle(.iconOnly)
                .frame(width: 20, height: 20)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .disabled(isDisabled || !context.state.isEnabled)
        .help(L10n.string("windows.tabGroups.menu", "Fenster-Tabs"))
        .accessibilityIdentifier("window-tab-groups-menu")
    }
}
