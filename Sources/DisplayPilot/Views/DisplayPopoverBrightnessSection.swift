import SwiftUI

extension DisplayPopoverView {
    var brightnessSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            keyRoutingControls

            if hasMirroredDisplays {
                StatusMessageView(
                    message: L10n.string(
                        "brightness.mirror.notice",
                        "Gespiegelte Displays erkannt: echte Helligkeit wirkt pro Gerät. Für den TV oder Monitor braucht DisplayPilot dessen eigenes Hardware-Backend."
                    ),
                    style: .info,
                    showsCopyButton: false
                )
            }

            ForEach(dimmingStore.displays) { display in
                BrightnessRow(
                    display: display,
                    isFocused: isFeatureEnabled(.focusedBrightnessKeys) &&
                        dimmingStore.followsFocusedDisplayForBrightnessKeys &&
                        dimmingStore.focusedDisplayID == display.id,
                    backendTitle: dimmingStore.brightnessBackendTitle(for: display.id),
                    usesHardwareBrightness: dimmingStore.usesHardwareBrightness(for: display.id),
                    isWorking: isSettingBrightness(display),
                    writeStatus: hardwareStore.brightnessWriteStatus(for: display),
                    brightness: Binding(
                        get: { dimmingStore.brightness(for: display.id) },
                        set: { dimmingStore.setBrightnessByUser($0, for: display) }
                    )
                )
            }

            if let error = dimmingStore.focusedBrightnessError {
                StatusMessageView(message: error, style: .error)
            }

            if let error = inputSwitchStore.focusedVolumeError {
                StatusMessageView(message: error, style: .error)
            }
        }
    }

    var keyRoutingControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.string("mediaKeys.routing.title", "Hardware-Tasten"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button(L10n.string("common.reset", "Reset")) {
                    dimmingStore.resetAll()
                }
                .font(.caption)
                .buttonStyle(.glass)
            }

            if isFeatureEnabled(.focusedBrightnessKeys) {
                Toggle(
                    L10n.string("brightness.cursorFocus", "Helligkeitstasten folgen Cursor-Monitor"),
                    isOn: $dimmingStore.followsFocusedDisplayForBrightnessKeys
                )
                .toggleStyle(.checkbox)
                .font(.caption)
                .help(L10n.string(
                    "brightness.cursorFocus.help",
                    "Die normalen Helligkeitstasten steuern den Monitor unter dem Cursor. Beim internen MacBook-Display lässt DisplayPilot macOS steuern."
                ))
            }

            if isFeatureEnabled(.focusedVolumeKeys), hasHardwareVolumeTarget {
                Toggle(
                    L10n.string("volume.cursorFocus.short", "Mac-Lautstärketasten an Cursor-TV/Monitor"),
                    isOn: $inputSwitchStore.followsFocusedDisplayForVolumeKeys
                )
                .toggleStyle(.checkbox)
                .font(.caption)
                .help(L10n.string(
                    "volume.cursorFocus.help",
                    "Optionales Tastenrouting für die physischen Mac-Tasten Lauter, Leiser und Stumm. Das ändert nur TV-/Monitor-Audio über webOS oder DDC/CI, nicht die normale macOS-Systemlautstärke."
                ))

                Text(L10n.string(
                    "volume.cursorFocus.caption",
                    "Nur auf einem kompatiblen TV oder Monitor fängt DisplayPilot Lauter, Leiser und Stumm ab und sendet sie an dieses Gerät. Auf dem MacBook oder bei nicht unterstützten Monitoren bleiben die Tasten bei macOS."
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var hasMirroredDisplays: Bool {
        dimmingStore.displays.contains { $0.isMirrored }
    }

    var hasHardwareVolumeTarget: Bool {
        dimmingStore.displays.contains { display in
            inputSwitchStore.volumeControl(
                for: display,
                ddcControls: hardwareStore.ddcControls(for: display)
            )
            .usesHardware
        }
    }

    func isSettingBrightness(_ display: DimmableDisplay) -> Bool {
        hardwareStore.workingControlID == DisplayHardwareStore.nativeBrightnessControlID(display: display) ||
            hardwareStore.workingControlID == DisplayHardwareStore.controlID(.brightness, display: display)
    }
}
