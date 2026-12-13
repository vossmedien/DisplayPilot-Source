import SwiftUI

struct WindowSnapGridPicker: View {
    let presets: [WindowSnapGridPreset]
    let areaPresets: [WindowSnapGridPreset]
    let isDisabled: Bool
    var showsLabels = true
    let onApply: (WindowSnapGridPreset) -> Void

    init(
        presets: [WindowSnapGridPreset],
        areaPresets: [WindowSnapGridPreset] = [],
        isDisabled: Bool,
        showsLabels: Bool = true,
        onApply: @escaping (WindowSnapGridPreset) -> Void
    ) {
        self.presets = presets
        self.areaPresets = areaPresets
        self.isDisabled = isDisabled
        self.showsLabels = showsLabels
        self.onApply = onApply
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label(
                    L10n.string("windows.grid.title", "Raster"),
                    systemImage: "square.grid.3x3"
                )
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

                Spacer()

                Text(L10n.string("windows.grid.size.3x3", "3 x 3"))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(presets) { gridPreset in
                    gridButton(gridPreset)
                }
            }

            if !areaPresets.isEmpty {
                Text(L10n.string("windows.grid.areas", "Bereiche"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)

                LazyVGrid(columns: areaColumns, spacing: 5) {
                    ForEach(areaPresets) { gridPreset in
                        gridButton(gridPreset)
                    }
                }
            }
        }
    }

    private func gridButton(_ gridPreset: WindowSnapGridPreset) -> some View {
        Button {
            onApply(gridPreset)
        } label: {
            WindowSnapGridCellLabel(preset: gridPreset, showsLabel: showsLabels)
        }
        .buttonStyle(.glass)
        .disabled(isDisabled)
        .help(gridPreset.accessibilityTitle)
    }

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(minimum: 36, maximum: 54), spacing: 5),
            count: 3
        )
    }

    private var areaColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 92), spacing: 5)]
    }
}

private struct WindowSnapGridCellLabel: View {
    let preset: WindowSnapGridPreset
    let showsLabel: Bool

    var body: some View {
        VStack(spacing: 2) {
            WindowSnapPresetPreview(preset: preset.preset, showsGrid: true)
                .frame(width: showsLabel ? 30 : 36, height: showsLabel ? 19 : 22)

            if showsLabel {
                Text(preset.title)
                    .font(.system(size: 8, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
        }
        .frame(maxWidth: .infinity, minHeight: showsLabel ? 34 : 30)
        .accessibilityLabel(preset.accessibilityTitle)
    }
}
