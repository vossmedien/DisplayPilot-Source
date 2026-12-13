import SwiftUI

struct WindowControlsCustomSnapGrid: View {
    let presets: [WindowSnapPreset]
    let isDisabled: Bool
    let onApply: (WindowSnapPreset) -> Void

    var body: some View {
        if !presets.isEmpty {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(presets) { preset in
                    Button {
                        onApply(preset)
                    } label: {
                        WindowControlsCustomSnapButtonLabel(preset: preset)
                    }
                    .buttonStyle(.glass)
                    .disabled(isDisabled)
                    .help(L10n.format(
                        "windows.customSnap.apply.named.help",
                        "%@ auf fokussiertes Fenster anwenden.",
                        preset.accessibilitySummary
                    ))
                }
            }
        }
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 124), spacing: 6)]
    }
}

private struct WindowControlsCustomSnapButtonLabel: View {
    let preset: WindowSnapPreset

    var body: some View {
        HStack(spacing: 5) {
            WindowSnapPresetPreview(preset: preset, showsGrid: false)
                .frame(width: 26, height: 17)

            VStack(alignment: .leading, spacing: 1) {
                Text(preset.displayName)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(preset.placementSummary)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
