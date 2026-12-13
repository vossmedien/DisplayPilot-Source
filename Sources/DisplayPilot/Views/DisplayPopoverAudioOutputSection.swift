import SwiftUI

struct DisplayPopoverAudioOutputSection: View {
    @ObservedObject var store: MultiOutputAudioStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string(
                "audio.multiOutput.detail",
                "Gleichzeitig über mehrere angeschlossene Geräte abspielen. Laufzeit und Lautstärke werden automatisch angeglichen."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if store.devices.isEmpty {
                Text(L10n.string("audio.multiOutput.noDevices", "Keine Ausgabegeräte gefunden."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(store.devices) { device in
                deviceRow(device)
            }

            HStack(spacing: 6) {
                if store.isActive {
                    Button {
                        store.deactivate()
                    } label: {
                        Label(L10n.string("audio.multiOutput.deactivate", "Beenden"), systemImage: "speaker.slash")
                    }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("audio-multi-output-deactivate")
                } else {
                    Button {
                        store.activate()
                    } label: {
                        Label(L10n.string("audio.multiOutput.activate", "Gemeinsam abspielen"), systemImage: "hifispeaker.2")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!store.canActivate)
                    .accessibilityIdentifier("audio-multi-output-activate")
                }

                Button {
                    store.calibrate()
                } label: {
                    Label(
                        store.isCalibrating
                            ? L10n.string("audio.calibration.running", "Misst …")
                            : L10n.string("audio.calibration.start", "Automatisch abgleichen"),
                        systemImage: "waveform.badge.mic"
                    )
                }
                .buttonStyle(.glass)
                .disabled(store.selectedConnectedDevices.count < 2 || store.isCalibrating || store.isWorking)
                .help(L10n.string(
                    "audio.calibration.help",
                    "Startet die gemeinsame Wiedergabe, spielt über jedes Gerät kurz einen Testton und gleicht Laufzeit und Lautstärke per Mikrofon an. Gemessen wird am Mikrofon: Für gleiche Lautstärke am Hörplatz das Mikrofon möglichst dorthin stellen."
                ))
                .accessibilityIdentifier("audio-multi-output-calibrate")

                Spacer()
            }
            .font(.caption)

            if let error = store.lastError {
                Text(error).font(.caption2).foregroundStyle(.orange)
            } else if let message = store.lastMessage {
                Text(message).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .onAppear { store.refresh() }
    }

    @ViewBuilder
    private func deviceRow(_ device: AudioOutputDevice) -> some View {
        let isSelected = store.state.selectedUIDs.contains(device.uid)
        VStack(alignment: .leading, spacing: 3) {
            Toggle(isOn: Binding(
                get: { isSelected },
                set: { store.setSelected($0, uid: device.uid) }
            )) {
                Text(device.name).font(.caption).lineLimit(1)
            }
            .toggleStyle(.checkbox)
            .disabled(store.isActive || store.isWorking)
            .accessibilityIdentifier("audio-multi-output-device-\(device.uid)")

            if isSelected {
                HStack(spacing: 6) {
                    Text(L10n.format(
                        "audio.multiOutput.delay",
                        "Verzögerung %d ms",
                        Int(store.compensationMilliseconds(for: device.uid).rounded())
                    ))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 110, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { store.state.trimMillisecondsByUID[device.uid] ?? 0 },
                            set: { store.setTrim($0, uid: device.uid) }
                        ),
                        in: MultiOutputAudioStore.trimRange,
                        step: 5
                    )
                    .controlSize(.mini)
                    .accessibilityLabel(L10n.format("audio.multiOutput.trim", "Feinabgleich für %@", device.name))
                }
                .padding(.leading, 20)

                HStack(spacing: 6) {
                    Text(L10n.format(
                        "audio.multiOutput.volume", "Lautstärke %d %%", Int((store.gain(for: device.uid) * 100).rounded())
                    ))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 110, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { store.gain(for: device.uid) },
                            set: { store.setGain($0, uid: device.uid) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.mini)
                    .accessibilityLabel(L10n.format("audio.multiOutput.volumeFor", "Lautstärke für %@", device.name))
                }
                .padding(.leading, 20)

                Picker(
                    L10n.string("audio.multiOutput.channelRole", "Kanal"),
                    selection: Binding(
                        get: { store.channelRole(for: device.uid) },
                        set: { store.setChannelRole($0, uid: device.uid) }
                    )
                ) {
                    ForEach(AudioChannelRole.allCases) { role in
                        Text(role.title).tag(role)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.mini)
                .font(.caption2)
                .padding(.leading, 20)
                .help(L10n.string(
                    "audio.multiOutput.channelRole.help",
                    "Welcher Teil des Stereo-Signals auf diesem Gerät spielt. Links und rechts aufgestellte Lautsprecher ergeben so ein breites Stereobild."
                ))
                .accessibilityLabel(L10n.format("audio.multiOutput.channelRoleFor", "Kanal für %@", device.name))
            }
        }
    }
}
