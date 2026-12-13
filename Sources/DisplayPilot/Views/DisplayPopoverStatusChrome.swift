import SwiftUI

extension DisplayPopoverView {
    var statusLine: some View {
        HStack(spacing: 6) {
            if isFeatureEnabled(.workspaces) {
                ControlCenterStatusBadge(
                    title: activeWorkspaceTitle,
                    systemImage: "rectangle.connected.to.line.below",
                    style: workspaceProfileStore.activeProfileID == nil ? .neutral : .accent
                )
            }

            ControlCenterStatusBadge(
                title: L10n.plural(
                    "popover.status.displays",
                    count: dimmingStore.displays.count,
                    zero: "Keine Displays",
                    one: "Ein Display",
                    other: "%d Displays"
                ),
                systemImage: "display.2",
                style: dimmingStore.displays.count > 1 ? .accent : .neutral
            )

            if isFeatureEnabled(.automation) {
                ControlCenterStatusBadge(
                    title: automationStatusTitle,
                    systemImage: "bolt.badge.automatic",
                    style: automationStore.enabledRuleCount > 0 ? .success : .neutral
                )
            }

            if isFeatureEnabled(.alwaysAwake), alwaysAwakeStore.isEnabled {
                ControlCenterStatusBadge(
                    title: alwaysAwakeStore.activeStatusTitle,
                    systemImage: "cup.and.saucer",
                    style: .success
                )
            }

            if isFeatureEnabled(.privacyGuard), privacyGuardStore.isPresentationModeActive {
                ControlCenterStatusBadge(
                    title: L10n.string("privacyGuard.presentation.badge", "Präsentation"),
                    systemImage: "checkmark.shield.fill",
                    style: .success
                )
            }
        }
    }

    private var automationStatusTitle: String {
        automationStore.enabledRuleCount == 0
            ? L10n.string("automation.enabledCount.none", "Keine Automationen")
            : L10n.plural(
                "automation.enabledCount",
                count: automationStore.enabledRuleCount,
                zero: "Keine aktiv",
                one: "Eine aktiv",
                other: "%d aktiv"
            )
    }

    func sectionBinding(_ section: PopoverSectionID) -> Binding<Bool> {
        Binding(
            get: { expandedSections.contains(section) },
            set: { isExpanded in
                if isExpanded {
                    expandedSections.insert(section)
                } else {
                    expandedSections.remove(section)
                }
            }
        )
    }
}
