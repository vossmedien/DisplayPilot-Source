import SwiftUI

extension DisplayPopoverView {
    var displayMonitorStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(displayMonitorItems) { item in
                    DisplayMonitorButton(item: item, isSelected: selectedMonitorID == item.id) {
                        handleMonitorButton(item)
                    }
                }
            }
            .padding(.bottom, 1)
        }
        .accessibilityLabel(L10n.string("popover.displays", "Displays"))
    }

    var activeWorkspaceTitle: String {
        guard let activeProfileID = workspaceProfileStore.activeProfileID,
              let profile = workspaceProfileStore.profiles.first(where: { $0.id == activeProfileID })
        else {
            return store.snapshot.state.title
        }

        return profile.name
    }

    func handleMonitorButton(_ item: DisplayMonitorItem) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.16)) {
            selectedMonitorID = selectedMonitorID == item.id ? nil : item.id
        }
    }
}
