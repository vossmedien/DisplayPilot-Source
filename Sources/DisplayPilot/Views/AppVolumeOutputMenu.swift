import SwiftUI

/// Compact choice of the output device for one app in the mixer.
struct AppVolumeOutputMenu: View {
    @ObservedObject var store: AppVolumeStore
    let entry: AppVolumeEntry

    private var systemTitle: String { L10n.string("appVolume.output.system", "Wie System") }

    private var currentTitle: String {
        switch store.outputState(for: entry) {
        case .system: systemTitle
        case .chosen(let name), .failed(let name), .paused(let name): name
        case .missing(let name): L10n.format("appVolume.output.disconnected", "%@ (nicht verbunden)", name)
        }
    }

    var body: some View {
        Menu {
            if store.isOutputPaused {
                Text(L10n.string(
                    "appVolume.output.pausedHint",
                    "Pausiert, solange auf mehreren Geräten gespielt wird"
                ))
            }
            Picker(L10n.string("appVolume.output", "Ausgabegerät"), selection: selection) {
                Text(systemTitle).tag("")
                ForEach(store.outputDevices ?? []) { device in
                    Text(device.name).tag(device.uid)
                }
                if case .missing = store.outputState(for: entry), let uid = entry.outputDeviceUID {
                    Text(currentTitle).tag(uid)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "hifispeaker")
                .foregroundStyle(entry.outputDeviceUID == nil ? Color.secondary : Color.accentColor)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.format("appVolume.output.help", "Ausgabegerät: %@", currentTitle))
        .accessibilityLabel(L10n.format("appVolume.output.for", "Ausgabegerät für %@", entry.name))
        .accessibilityValue(currentTitle)
        .accessibilityIdentifier("app-volume-output-\(entry.bundleIdentifier)")
    }

    private var selection: Binding<String> {
        Binding(
            get: { entry.outputDeviceUID ?? "" },
            set: { uid in
                guard uid != (entry.outputDeviceUID ?? "") else { return }
                let device = store.outputDevices?.first { $0.uid == uid }
                guard uid.isEmpty || device != nil else { return }
                store.setOutput(device, for: entry.bundleIdentifier, name: entry.name)
            }
        )
    }
}
