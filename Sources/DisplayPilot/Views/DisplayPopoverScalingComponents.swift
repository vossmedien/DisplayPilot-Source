import SwiftUI

struct ScalingGroupSlider: View {
    let position: Double
    let isDisabled: Bool
    let onSelect: (Double) -> Void

    @State private var sliderValue = 0.5

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label(L10n.string("scaling.allDisplays", "Alle Displays"), systemImage: "slider.horizontal.3")
                    .font(.caption.weight(.semibold))

                Spacer()

                Text(L10n.string("scaling.sync", "Synchron"))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())
            }

            Slider(
                value: Binding(
                    get: { sliderValue },
                    set: { sliderValue = $0 }
                ),
                in: 0...1,
                step: 0.25,
                onEditingChanged: { isEditing in
                    if !isEditing {
                        onSelect(sliderValue)
                    }
                }
            )
            .controlSize(.small)
            .disabled(isDisabled)

            ScalingSliderLabels()
        }
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.primary.opacity(0.10), lineWidth: 1)
        }
        .onAppear {
            syncSliderValue()
        }
        .onChange(of: position) {
            syncSliderValue()
        }
    }

    private func syncSliderValue() {
        sliderValue = min(max(position, 0), 1)
    }
}

struct ScalingDisplayRow: View {
    let display: DimmableDisplay
    let currentOption: DisplayScaleOption?
    let options: [DisplayScaleOption]
    let diagnosticSummary: String
    let isDisabled: Bool
    let onSelect: (DisplayScaleOption) -> Void

    @State private var sliderValue: Double = 0
    @State private var isHovered = false

    private var sliderDomain: ScalingSliderDomain {
        ScalingSliderDomain(optionCount: options.count)
    }

    private var selectedOption: DisplayScaleOption? {
        guard let selectedIndex = sliderDomain.selectedIndex(for: sliderValue),
              options.indices.contains(selectedIndex)
        else {
            return nil
        }

        return options[selectedIndex]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Image(systemName: display.isBuiltIn ? "macbook" : "display")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    Text(display.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(currentOption.map(detailText(for:)) ?? L10n.string("scaling.current.unknown", "Aktuelle Skalierung unbekannt"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer()

                Text(selectedOption.map(menuTitle(for:)) ?? L10n.string("scaling.current.unknown", "Aktuelle Skalierung unbekannt"))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(width: 142, alignment: .trailing)
            }

            if let sliderRange = sliderDomain.interactiveRange {
                Slider(
                    value: Binding(
                        get: { sliderDomain.clampedValue(sliderValue) },
                        set: { sliderValue = sliderDomain.clampedValue($0) }
                    ),
                    in: sliderRange,
                    step: 1,
                    onEditingChanged: { isEditing in
                        if !isEditing {
                            applySelectedOption()
                        }
                    }
                )
                .controlSize(.small)
                .disabled(isDisabled)
                .help(selectedOption.map(menuTitle(for:)) ?? L10n.string("scaling.select.help", "Skalierung für dieses Display wählen."))
            } else {
                ScalingFixedSliderTrack()
            }

            ScalingSliderLabels()

            Text(diagnosticSummary)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(8)
        .background(rowFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(rowStroke, lineWidth: 1)
        }
        .onHover { isHovered = $0 }
        .onAppear {
            syncSliderValue()
        }
        .onChange(of: currentOption?.id) {
            syncSliderValue()
        }
        .onChange(of: options.map(\.id).joined(separator: "|")) {
            syncSliderValue()
        }
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
    }

    private func menuTitle(for option: DisplayScaleOption) -> String {
        "\(option.title) · \(option.detail)"
    }

    private func detailText(for option: DisplayScaleOption) -> String {
        L10n.format("scaling.current.format", "Aktuell: %@", menuTitle(for: option))
    }

    private func syncSliderValue() {
        guard let currentOption,
              let index = options.firstIndex(where: { $0.id == currentOption.id })
        else {
            sliderValue = sliderDomain.clampedValue(sliderValue)
            return
        }

        sliderValue = Double(index)
    }

    private func applySelectedOption() {
        guard let selectedOption,
              selectedOption.id != currentOption?.id
        else {
            return
        }

        onSelect(selectedOption)
    }

    private var rowFill: some ShapeStyle {
        if isHovered && !isDisabled {
            return AnyShapeStyle(.primary.opacity(0.07))
        }

        return AnyShapeStyle(.thinMaterial)
    }

    private var rowStroke: Color {
        if isHovered && !isDisabled {
            return .primary.opacity(0.25)
        }

        return .primary.opacity(0.10)
    }
}
