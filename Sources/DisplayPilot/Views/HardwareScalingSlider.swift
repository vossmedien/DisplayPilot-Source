import SwiftUI

struct HardwareScalingSlider: View {
    let options: [DisplayScaleOption]
    let currentOption: DisplayScaleOption?
    let isDisabled: Bool
    let onSelect: (DisplayScaleOption) -> Void

    @State private var sliderValue: Double = 0

    private var sliderDomain: ScalingSliderDomain {
        ScalingSliderDomain(optionCount: options.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.string("popover.scaling", "Skalierung"))
                    .font(.caption.weight(.semibold))

                Spacer()

                Text(selectedOption.map { "\($0.title) · \($0.detail)" } ?? L10n.string("scaling.current.unknown", "Aktuelle Skalierung unbekannt"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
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
            } else {
                ScalingFixedSliderTrack()
            }

            HStack(spacing: 8) {
                ScalingPreviewPill(
                    title: L10n.string("scaling.preview.target", "Ziel"),
                    option: selectedOption
                )

                ScalingPreviewPill(
                    title: L10n.string("scaling.preview.current", "Aktuell"),
                    option: currentOption
                )
            }

            HStack {
                Text(L10n.string("scaling.largerText", "Größer"))
                Spacer()
                Text(L10n.string("scaling.moreSpace", "Mehr Platz"))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .onAppear(perform: sync)
        .onChange(of: currentOption?.id) { sync() }
        .onChange(of: options.map(\.id).joined(separator: "|")) { sync() }
    }

    private var selectedOption: DisplayScaleOption? {
        guard let index = sliderDomain.selectedIndex(for: sliderValue),
              options.indices.contains(index)
        else {
            return nil
        }

        return options[index]
    }

    private func sync() {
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
}

struct ScalingPreviewPill: View {
    let title: String
    let option: DisplayScaleOption?

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(option.map { "\($0.title) · \($0.detail)" } ?? L10n.string("scaling.current.unknown", "Aktuelle Skalierung unbekannt"))
                .font(.caption2.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(.thinMaterial, in: Capsule())
        .help(option.map { "\($0.title) · \($0.detail)" } ?? "")
    }
}
