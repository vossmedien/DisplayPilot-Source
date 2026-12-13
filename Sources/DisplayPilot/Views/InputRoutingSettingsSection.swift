import SwiftUI

struct InputRoutingSettingsSection: View {
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var displayNameStore: DisplayNameStore
    @ObservedObject var dimmingStore: DimmingStore

    let profileColumnWidth: CGFloat = 138
    let monitorColumnWidth: CGFloat = 128
    let panelService = InputRoutingProfilePanelService()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            profileStrip
            routingMatrix
            readbackActions
            statusMessages
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var connectedInputDevices: [DisplayInputDevice] {
        inputSwitchStore.connectedDevices(for: dimmingStore.displays)
    }
}
