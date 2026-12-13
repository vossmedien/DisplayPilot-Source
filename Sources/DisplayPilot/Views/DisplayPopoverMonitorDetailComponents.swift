import SwiftUI

struct DisplayPopoverMonitorDetailHeader: View {
    let item: DisplayMonitorItem
    let display: DimmableDisplay?
    @ObservedObject var displayNameStore: DisplayNameStore

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.systemImage)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 18)

            if let display {
                TextField(
                    item.title,
                    text: Binding(
                        get: {
                            let customName = displayNameStore.customName(for: display)
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            return customName.isEmpty ? displayNameStore.displayName(for: display) : customName
                        },
                        set: { displayNameStore.setCustomName($0, for: display) }
                    )
                )
                .textFieldStyle(.roundedBorder)
            } else {
                Text(item.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }

            Spacer()

            Label(
                item.isActive ? L10n.string("power.status.active", "macOS: aktiv") : L10n.string("power.status.inactive", "macOS: inaktiv"),
                systemImage: item.isActive ? "checkmark.circle.fill" : "minus.circle"
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle(item.isActive ? .green : .secondary)
            .labelStyle(.titleAndIcon)
        }
    }
}

struct DisplayPopoverMonitorBrightnessRow: View {
    let display: DimmableDisplay
    @ObservedObject var dimmingStore: DimmingStore
    @ObservedObject var hardwareStore: DisplayHardwareStore

    @State private var isEditing = false
    @State private var sliderValue = 1.0
    @State private var lastSentValue: Double?
    @State private var pendingCommitTask: Task<Void, Never>?

    var body: some View {
        let currentBrightness = dimmingStore.brightness(for: display.id)
        let isWorking = hardwareStore.workingControlID == DisplayHardwareStore.nativeBrightnessControlID(display: display) ||
            hardwareStore.workingControlID == DisplayHardwareStore.controlID(.brightness, display: display)

        HStack(spacing: 8) {
            Label(L10n.string("popover.brightness", "Helligkeit"), systemImage: "sun.max")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)

            Slider(
                value: Binding(
                    get: { sliderValue },
                    set: { setSliderValue($0) }
                ),
                in: 0...1,
                onEditingChanged: { isEditing in
                    self.isEditing = isEditing
                    if !isEditing {
                        commitSliderValue()
                    }
                }
            )
            .controlSize(.small)
            .help(dimmingStore.usesHardwareBrightness(for: display.id)
                ? L10n.string("brightness.hardware.help", "Ändert die echte Display-Helligkeit.")
                : L10n.string("brightness.software.help", "Software-Abdunklung über ein Overlay. Bei 0 % wird der Bildschirm vollständig schwarz und verdeckt auch den Cursor, solange ein anderer Bildschirm über 0 % bleibt."))

            Text(dimmingStore.brightnessBackendTitle(for: display.id))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(dimmingStore.usesHardwareBrightness(for: display.id) ? .green : .orange)
                .lineLimit(1)
                .frame(width: 74, alignment: .trailing)
                .help(dimmingStore.usesHardwareBrightness(for: display.id)
                    ? L10n.string("brightness.hardware.help", "Ändert die echte Display-Helligkeit.")
                    : L10n.string("brightness.software.help", "Software-Abdunklung über ein Overlay. Bei 0 % wird der Bildschirm vollständig schwarz und verdeckt auch den Cursor, solange ein anderer Bildschirm über 0 % bleibt."))
        }
        .onAppear { syncSliderValue(currentBrightness) }
        .onChange(of: currentBrightness) { _, newValue in
            guard !isEditing else {
                return
            }
            syncSliderValue(newValue)
        }
        .onChange(of: isWorking) { wasWorking, isWorking in
            if wasWorking && !isWorking && !isEditing {
                syncSliderValue(currentBrightness)
            }
        }
        .onDisappear {
            pendingCommitTask?.cancel()
        }
    }

    private func setSliderValue(_ newValue: Double) {
        sliderValue = newValue
        if dimmingStore.usesHardwareBrightness(for: display.id) {
            scheduleSliderCommit(newValue)
        } else {
            commitSliderValue(newValue)
        }
    }

    private func scheduleSliderCommit(_ newValue: Double) {
        pendingCommitTask?.cancel()
        pendingCommitTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: SliderCommitTiming.interactiveHardwareDelayNanoseconds)
            guard !Task.isCancelled else {
                return
            }
            commitSliderValue(newValue)
        }
    }

    private func commitSliderValue(_ valueToSend: Double? = nil) {
        pendingCommitTask?.cancel()
        pendingCommitTask = nil
        let outgoingValue = valueToSend ?? sliderValue
        guard !matchesLastSentValue(outgoingValue) else {
            return
        }

        lastSentValue = outgoingValue
        dimmingStore.setBrightnessByUser(outgoingValue, for: display)
    }

    private func syncSliderValue(_ newValue: Double) {
        sliderValue = newValue
        lastSentValue = newValue
    }

    private func matchesLastSentValue(_ value: Double) -> Bool {
        guard let lastSentValue else {
            return false
        }

        return abs(lastSentValue - value) < 0.0005
    }
}

struct DisplayPopoverMonitorActionRow: View {
    let item: DisplayMonitorItem
    let isWorking: Bool
    let setExternalDisplayActive: (Bool) -> Void
    let openSection: (PopoverSectionID) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if !item.isBuiltIn {
                Button {
                    setExternalDisplayActive(!item.isActive)
                } label: {
                    Label(
                        item.isActive ? L10n.string("power.deactivate", "Inaktiv") : L10n.string("power.activate", "Aktiv"),
                        systemImage: item.isActive ? "minus.circle" : "checkmark.circle"
                    )
                }
                .buttonStyle(.glass)
                .disabled(isWorking)
            }

            Button {
                openSection(.scaling)
            } label: {
                Label(L10n.string("popover.scaling", "Skalierung"), systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.glass)

            if !item.isBuiltIn {
                Button {
                    openSection(.inputs)
                } label: {
                    Label(L10n.string("popover.inputs", "Inputs"), systemImage: "cable.connector")
                }
                .buttonStyle(.glass)

            }

            Spacer()
        }
        .font(.caption)
    }
}

struct DisplayPopoverSwitchedOffMonitorRow: View {
    let isWorking: Bool
    let reactivate: () -> Void
    /// Wakes a network-controlled TV and switches it back on, when configured.
    var powerOn: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.string(
                "display.switchedOff.detail",
                "Dieses Display ist angeschlossen, aber per Software ausgeschaltet. macOS blendet es aus, auch nach erneutem Einstecken."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Button(action: reactivate) {
                    Label(L10n.string("display.switchedOff.reactivate", "Wieder einschalten"), systemImage: "power")
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("display-reactivate")

                if let powerOn {
                    Button(action: powerOn) {
                        Label(L10n.string("display.switchedOff.powerOn", "TV an"), systemImage: "tv")
                    }
                    .buttonStyle(.glass)
                    .help(L10n.string(
                        "display.switchedOff.powerOnHelp", "Schaltet den TV über webOS/Wake-on-LAN ein und das Display wieder ein."
                    ))
                    .accessibilityIdentifier("display-power-on")
                }
            }
            .disabled(isWorking)
        }
        .font(.caption)
    }
}
