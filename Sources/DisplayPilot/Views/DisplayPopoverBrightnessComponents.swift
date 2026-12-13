import SwiftUI

struct BrightnessRow: View {
    let display: DimmableDisplay
    let isFocused: Bool
    let backendTitle: String
    let usesHardwareBrightness: Bool
    let isWorking: Bool
    let writeStatus: HardwareControlWriteStatus?
    @Binding var brightness: Double
    @State private var isHovered = false
    @State private var isEditing = false
    @State private var sliderValue = 1.0
    @State private var lastSentValue: Double?
    @State private var pendingCommitTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: display.isBuiltIn ? "macbook" : "display")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 20)

                Text(display.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)

                Spacer()

                Text(backendTitle)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(usesHardwareBrightness ? .green : .orange)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())
                    .help(usesHardwareBrightness
                        ? L10n.string("brightness.hardware.help", "Ändert die echte Display-Helligkeit.")
                        : L10n.string("brightness.software.help", "Software-Abdunklung über ein Overlay. Bei 0 % wird der Bildschirm vollständig schwarz und verdeckt auch den Cursor, solange ein anderer Bildschirm über 0 % bleibt."))

                if isFocused {
                    Label(L10n.string("brightness.cursor", "Cursor"), systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.thinMaterial, in: Capsule())
                        .help(L10n.string("brightness.cursor.help", "Der Cursor liegt aktuell auf diesem Monitor."))
                }

                HardwareSliderValueIndicator(value: sliderValue, isWorking: isWorking)
                    .help(valueIndicatorHelp)
            }

            Slider(
                value: Binding(
                    get: { sliderValue },
                    set: { setSliderValue($0) }
                ),
                in: 0.0...1.0,
                step: 0.01,
                onEditingChanged: { isEditing in
                    self.isEditing = isEditing
                    if !isEditing {
                        commitSliderValue()
                    }
                }
            )
                .controlSize(.small)

            HardwareControlWriteStatusLine(status: writeStatus)
        }
        .padding(8)
        .background(rowFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(rowStroke, lineWidth: isFocused ? 1.35 : 1)
        }
        .onAppear { syncSliderValue(brightness) }
        .onChange(of: brightness) { _, newValue in
            guard !isEditing else {
                return
            }
            syncSliderValue(newValue)
        }
        .onChange(of: isWorking) { wasWorking, isWorking in
            if wasWorking && !isWorking && !isEditing {
                syncSliderValue(brightness)
            }
        }
        .onDisappear {
            pendingCommitTask?.cancel()
        }
        .onHover { isHovered = $0 }
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
        .displayPilotAnimation(.snappy(duration: 0.14), value: isFocused)
    }

    private var rowFill: some ShapeStyle {
        if isFocused {
            return AnyShapeStyle(.green.opacity(0.12))
        }

        if isHovered {
            return AnyShapeStyle(.primary.opacity(0.07))
        }

        return AnyShapeStyle(.thinMaterial)
    }

    private var rowStroke: Color {
        if isFocused {
            return .green.opacity(0.85)
        }

        if isHovered {
            return .primary.opacity(0.25)
        }

        return .primary.opacity(0.10)
    }

    private var valueIndicatorHelp: String {
        isWorking
            ? L10n.string(
                "brightness.setting.help",
                "DisplayPilot setzt die Hardware-Helligkeit. Der Regler bleibt beim gewählten Zielwert, auch wenn der Monitor verzögert zurückmeldet."
            )
            : L10n.string("brightness.value.help", "Aktueller Helligkeitswert dieses Reglers.")
    }

    private func setSliderValue(_ newValue: Double) {
        sliderValue = newValue
        if usesHardwareBrightness {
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
        brightness = outgoingValue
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
