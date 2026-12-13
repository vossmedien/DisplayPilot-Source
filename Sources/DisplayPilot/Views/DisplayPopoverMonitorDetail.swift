import SwiftUI

extension DisplayPopoverView {
    @ViewBuilder
    var selectedMonitorDetail: some View {
        if let item = selectedMonitorItem {
            VStack(alignment: .leading, spacing: 8) {
                DisplayPopoverMonitorDetailHeader(
                    item: item,
                    display: selectedDimmableDisplay(for: item),
                    displayNameStore: displayNameStore
                )

                if let display = selectedDimmableDisplay(for: item) {
                    DisplayPopoverMonitorBrightnessRow(
                        display: display,
                        dimmingStore: dimmingStore,
                        hardwareStore: hardwareStore
                    )
                }

                if item.isSwitchedOff {
                    let disabled = store.snapshot.disabledDisplays.first(where: { $0.id == item.id })
                    let canWakeTV = disabled?.knownIdentity == .lg
                        && !inputSwitchStore.lgHost.trimmingCharacters(in: .whitespaces).isEmpty
                    DisplayPopoverSwitchedOffMonitorRow(
                        isWorking: store.isWorking || inputSwitchStore.isWorking,
                        reactivate: {
                            guard let disabled else { return }
                            store.reactivateDisabledDisplay(disabled)
                        },
                        powerOn: canWakeTV ? {
                            // Wake the TV, then switch the display back on through the same verified path.
                            inputSwitchStore.setConfiguredLGPower(isOn: true)
                            guard let disabled else { return }
                            store.reactivateDisabledDisplay(disabled)
                        } : nil
                    )
                } else {
                    DisplayPopoverMonitorActionRow(
                        item: item,
                        isWorking: store.isWorking,
                        setExternalDisplayActive: { isActive in
                            store.setExternalDisplayKey(item.id, isActive: isActive)
                            expandedSections.insert(.displays)
                        },
                        openSection: { expandedSections.insert($0) }
                    )
                }
            }
            .padding(9)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.accentColor.opacity(0.22), lineWidth: 1)
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    var selectedMonitorItem: DisplayMonitorItem? {
        guard let selectedMonitorID else {
            return nil
        }

        return displayMonitorItems.first { $0.id == selectedMonitorID }
    }

    func selectedDimmableDisplay(for item: DisplayMonitorItem) -> DimmableDisplay? {
        dimmingStore.displays.first {
            DisplayConnection.key(for: $0) == item.id || $0.id == item.displayID
        }
    }
}
