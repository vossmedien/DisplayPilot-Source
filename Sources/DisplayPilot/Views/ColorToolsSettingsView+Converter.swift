import AppKit
import SwiftUI

extension ColorToolsSettingsView {
    var converterView: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(
                L10n.string("extension.color.converter.input", "Farbcode eingeben"),
                text: $converterInput
            )
            .textFieldStyle(.roundedBorder)
            if let value = try? converter.parse(converterInput) {
                let previewLayout = featureCenterTextSize.usesStackedControls
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                previewLayout {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(
                            red: value.clamped.red,
                            green: value.clamped.green,
                            blue: value.clamped.blue,
                            opacity: value.alpha
                        ))
                        .frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(ColorTextFormat.allCases) { format in
                            outputButton(value: value, format: format)
                        }
                    }
                }
                contrastView(foreground: value)
            } else {
                Label(
                    L10n.string("extension.color.error.invalidValue", "Der Farbwert ist ungültig."),
                    systemImage: "exclamationmark.triangle"
                )
                .featureCenterFont(.caption)
                .foregroundStyle(.orange)
            }
        }
    }

    private func outputButton(value: ColorValue, format: ColorTextFormat) -> some View {
        let output = converter.format(value, as: format)
        return Button {
            Task {
                do {
                    try await ClipboardCopyCenter.shared.copyGeneratedColor(
                        value,
                        formattedValue: output,
                        format: format
                    )
                } catch {
                    DisplayPilotLog.clipboard.error("Color converter copy failed without content disclosure")
                }
            }
        } label: {
            if featureCenterTextSize.usesStackedControls {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(formatTitle(format))
                        Spacer()
                        Image(systemName: "doc.on.doc")
                    }
                    Text(output)
                        .featureCenterFont(.caption, design: .monospaced)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack {
                    Text(formatTitle(format)).frame(width: 68 * featureCenterTextSize.scale, alignment: .leading)
                    Text(output)
                        .featureCenterFont(.caption, design: .monospaced)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Image(systemName: "doc.on.doc")
                }
            }
        }
        .buttonStyle(.plain)
        .help(L10n.string("common.copy", "Kopieren"))
    }

    private func contrastView(foreground: ColorValue) -> some View {
        let contrastLayout = featureCenterTextSize.usesStackedControls
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 9))
        return contrastLayout {
            Text(L10n.string("extension.color.contrast.against", "Kontrast gegen"))
                .featureCenterFont(.caption)
            TextField("#FFFFFF", text: $comparisonInput)
                .textFieldStyle(.roundedBorder)
                .frame(
                    minWidth: 110 * featureCenterTextSize.scale,
                    maxWidth: featureCenterTextSize.usesStackedControls ? .infinity : 110 * featureCenterTextSize.scale
                )
            if let background = try? converter.parse(comparisonInput) {
                let result = contrastService.contrast(foreground: foreground, background: background)
                HStack(spacing: 9) {
                Text(String(format: "%.2f:1", result.ratio))
                    .featureCenterFont(.caption, weight: .semibold)
                    .monospacedDigit()
                Text(contrastRatingTitle(result.normalTextRating))
                    .featureCenterFont(.caption2, weight: .bold)
                    .foregroundStyle(result.normalTextRating == .fail ? .orange : .green)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func formatTitle(_ format: ColorTextFormat) -> String {
        switch format {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .lch: "LCH"
        case .oklch: "OKLCH"
        case .cmyk: "CMYK"
        case .displayP3: "Display P3"
        }
    }

    private func contrastRatingTitle(_ rating: ColorContrastRating) -> String {
        switch rating {
        case .fail:
            L10n.string("extension.color.contrast.fail", "Nicht bestanden")
        case .aaLarge:
            L10n.string("extension.color.contrast.aaLarge", "AA für große Schrift")
        case .aa:
            L10n.string("extension.color.contrast.aa", "AA")
        case .aaa:
            L10n.string("extension.color.contrast.aaa", "AAA")
        }
    }
}
