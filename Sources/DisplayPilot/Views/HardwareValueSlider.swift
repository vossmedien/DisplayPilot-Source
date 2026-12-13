import SwiftUI

struct HardwareValueSlider: View {
    let title: String
    let subtitle: String
    let value: Double
    let isDisabled: Bool
    let isWorking: Bool
    var backendLabel: String?
    var commitsContinuously = false
    var allowsInteractionWhileWorking = false
    var action: HardwareControlAction?
    var writeStatus: HardwareControlWriteStatus? = nil
    let onChange: (Double) -> Void

    @State private var sliderValue = 1.0
    @State private var isEditing = false
    @State private var lastSentValue: Double?
    @State private var pendingCommitTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption.weight(.semibold))

                if let backendLabel {
                    Text(backendLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(badgeColor)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badgeColor.opacity(0.12), in: Capsule())
                        .help(subtitle)
                }

                Spacer()

                HardwareSliderValueIndicator(value: sliderValue, isWorking: isWorking)

                if let action {
                    Button {
                        action.action()
                    } label: {
                        Image(systemName: action.symbolName)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .foregroundStyle(action.isActive ? Color.accentColor : Color.secondary)
                    .disabled(action.isDisabled)
                    .help(action.help)
                }
            }

            Slider(
                value: Binding(
                    get: { sliderValue },
                    set: { setSliderValue($0) }
                ),
                in: 0...1,
                step: 0.01,
                onEditingChanged: { isEditing in
                    self.isEditing = isEditing
                    if !isEditing {
                        commitSliderValue()
                    }
                }
            )
            .controlSize(.small)
            .disabled(isDisabled || (isWorking && !allowsInteractionWhileWorking))

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(isDisabled ? .secondary : .tertiary)
                .lineLimit(2)

            HardwareControlWriteStatusLine(status: writeStatus)
        }
        .onAppear { syncSliderValue(value) }
        .onChange(of: value) { _, newValue in
            guard !isEditing else {
                return
            }
            syncSliderValue(newValue)
        }
        .onChange(of: isWorking) { wasWorking, isWorking in
            if wasWorking && !isWorking && !isEditing {
                syncSliderValue(value)
            }
        }
        .onDisappear {
            pendingCommitTask?.cancel()
        }
    }

    private func setSliderValue(_ newValue: Double) {
        sliderValue = newValue
        if commitsContinuously {
            scheduleSliderCommit(newValue)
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
        onChange(outgoingValue)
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

    private func syncSliderValue(_ newValue: Double) {
        sliderValue = newValue
        lastSentValue = commitsContinuously ? newValue : nil
    }

    private func matchesLastSentValue(_ value: Double) -> Bool {
        guard let lastSentValue else {
            return false
        }

        return abs(lastSentValue - value) < 0.0005
    }

    private var badgeColor: Color {
        isDisabled ? .secondary : .green
    }
}
