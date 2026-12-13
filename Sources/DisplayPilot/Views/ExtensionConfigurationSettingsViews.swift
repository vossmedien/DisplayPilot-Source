import SwiftUI

struct ColorSamplerSettingsView: View {
    @Environment(\.featureCenterTextSize) private var featureCenterTextSize
    @ObservedObject var store: ExtensionPlatformStore
    let state: DisplayPilotExtensionSettings

    var body: some View {
        let configuration = ColorSamplerConfiguration(configuration: state.configuration)
        let rowLayout = featureCenterTextSize.usesStackedControls
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            rowLayout {
                Text(L10n.string("extension.colorSampler.output", "Ausgabeformat"))
                if !featureCenterTextSize.usesStackedControls { Spacer() }
                FeatureCenterNativePicker(
                    selection: formatBinding(configuration), options: ColorTextFormat.allCases,
                    accessibilityLabel: L10n.string("extension.colorSampler.output", "Ausgabeformat"),
                    accessibilityIdentifier: "feature-color-output", title: formatTitle
                )
                .frame(
                    minWidth: 150 * featureCenterTextSize.scale,
                    maxWidth: featureCenterTextSize.usesStackedControls ? .infinity : 150 * featureCenterTextSize.scale
                )
            }
            Toggle(
                L10n.string("extension.colorSampler.uppercase", "HEX-Buchstaben groß schreiben"),
                isOn: boolBinding(configuration, \.formatting.usesUppercaseHex)
            )
            Toggle(
                L10n.string("extension.colorSampler.history", "Aufnahmen im Zwischenablageverlauf speichern"),
                isOn: boolBinding(configuration, \.storesInClipboardHistory)
            )
        }
        .featureCenterFont(.subheadline)
    }

    private func formatBinding(_ configuration: ColorSamplerConfiguration) -> Binding<ColorTextFormat> {
        Binding(get: { configuration.outputFormat }, set: { value in
            var next = configuration
            next.outputFormat = value
            store.updateConfiguration(extensionID: .colorSampler) { $0 = next.extensionValues }
        })
    }

    private func boolBinding(
        _ configuration: ColorSamplerConfiguration,
        _ keyPath: WritableKeyPath<ColorSamplerConfiguration, Bool>
    ) -> Binding<Bool> {
        Binding(get: { configuration[keyPath: keyPath] }, set: { value in
            var next = configuration
            next[keyPath: keyPath] = value
            store.updateConfiguration(extensionID: .colorSampler) { $0 = next.extensionValues }
        })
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
}

struct ScreenTextCaptureSettingsView: View {
    @Environment(\.featureCenterTextSize) private var featureCenterTextSize
    @ObservedObject var store: ExtensionPlatformStore
    let state: DisplayPilotExtensionSettings

    var body: some View {
        let configuration = ScreenTextCaptureConfiguration(configuration: state.configuration)
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            outputPicker(configuration)
            actionPicker(configuration)
            Toggle(
                L10n.string("extension.ocr.quickCopyToast", "Bestätigung nach Schnellkopie anzeigen"),
                isOn: boolBinding(configuration, \.showsQuickCopyToast)
            )
            Toggle(
                L10n.string("extension.ocr.quickCopyFast", "Beschleunigte Erkennung bei Schnellkopie"),
                isOn: boolBinding(configuration, \.quickCopyUsesFastRecognition)
            )
            Toggle(
                L10n.string("extension.ocr.preserveLines", "Zeilenumbrüche erhalten"),
                isOn: boolBinding(configuration, \.recognition.preservesLineBreaks)
            )
            Toggle(
                L10n.string("extension.ocr.language.auto", "Sprache automatisch erkennen"),
                isOn: boolBinding(configuration, \.recognition.automaticallyDetectsLanguage)
            )
            languageField(configuration)
            Toggle(
                L10n.string("extension.ocr.languageCorrection", "Sprachkorrektur verwenden"),
                isOn: boolBinding(configuration, \.recognition.usesLanguageCorrection)
            )
            Toggle(
                L10n.string("extension.ocr.accurate", "Genauere Erkennung (langsamer)"),
                isOn: boolBinding(configuration, \.recognition.prefersAccuracy)
            )
        }
        .featureCenterFont(.subheadline)
    }

    private var rowLayout: AnyLayout {
        featureCenterTextSize.usesStackedControls
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout())
    }

    private func outputPicker(_ configuration: ScreenTextCaptureConfiguration) -> some View {
        rowLayout {
            Text(L10n.string("extension.ocr.output", "Ausgabe"))
            if !featureCenterTextSize.usesStackedControls { Spacer() }
            FeatureCenterNativePicker(
                selection: formatBinding(configuration), options: [.plainText, .markdown, .table],
                accessibilityLabel: L10n.string("extension.ocr.output", "Ausgabe"),
                accessibilityIdentifier: "feature-ocr-output"
            ) { format in
                switch format {
                case .plainText: L10n.string("extension.ocr.output.plain", "Text")
                case .markdown: L10n.string("extension.ocr.output.markdown", "Markdown")
                case .table: L10n.string("extension.ocr.output.table", "Tabelle")
                }
            }
            .frame(
                minWidth: 150 * featureCenterTextSize.scale,
                maxWidth: featureCenterTextSize.usesStackedControls ? .infinity : 150 * featureCenterTextSize.scale
            )
        }
    }

    private func actionPicker(_ configuration: ScreenTextCaptureConfiguration) -> some View {
        rowLayout {
            Text(L10n.string("extension.ocr.defaultAction", "Nach der Erkennung"))
            if !featureCenterTextSize.usesStackedControls { Spacer() }
            FeatureCenterNativePicker(
                selection: actionBinding(configuration), options: [.review, .copyOnly, .copyAndStore],
                accessibilityLabel: L10n.string("extension.ocr.defaultAction", "Nach der Erkennung"),
                accessibilityIdentifier: "feature-ocr-action"
            ) { action in
                switch action {
                case .review: L10n.string("extension.ocr.action.review", "Prüfen und bearbeiten")
                case .copyOnly: L10n.string("extension.ocr.action.copy", "Nur kopieren")
                case .copyAndStore: L10n.string("extension.ocr.action.store", "Kopieren und speichern")
                }
            }
            .frame(
                minWidth: 190 * featureCenterTextSize.scale,
                maxWidth: featureCenterTextSize.usesStackedControls ? .infinity : 190 * featureCenterTextSize.scale
            )
        }
    }

    private func languageField(_ configuration: ScreenTextCaptureConfiguration) -> some View {
        rowLayout {
            Text(L10n.string("extension.ocr.languages", "Bevorzugte Sprachen"))
            if !featureCenterTextSize.usesStackedControls { Spacer() }
            TextField("de-DE, en-US", text: languagesBinding(configuration))
                .textFieldStyle(.roundedBorder)
                .frame(
                    minWidth: 190 * featureCenterTextSize.scale,
                    maxWidth: featureCenterTextSize.usesStackedControls ? .infinity : 190 * featureCenterTextSize.scale
                )
                .help(L10n.string(
                    "extension.ocr.languages.help",
                    "Kommagetrennte Vision-Sprachcodes; leer nutzt die automatische Erkennung."
                ))
        }
    }

    private func formatBinding(_ configuration: ScreenTextCaptureConfiguration) -> Binding<ScreenTextOutputFormat> {
        Binding(get: { configuration.recognition.outputFormat }, set: { value in
            var next = configuration
            next.recognition.outputFormat = value
            store.updateConfiguration(extensionID: .screenTextCapture) { $0 = next.extensionValues }
        })
    }

    private func actionBinding(
        _ configuration: ScreenTextCaptureConfiguration
    ) -> Binding<ScreenTextCaptureDefaultAction> {
        Binding(get: { configuration.defaultAction }, set: { value in
            var next = configuration
            next.defaultAction = value
            store.updateConfiguration(extensionID: .screenTextCapture) { $0 = next.extensionValues }
        })
    }

    private func boolBinding(
        _ configuration: ScreenTextCaptureConfiguration,
        _ keyPath: WritableKeyPath<ScreenTextCaptureConfiguration, Bool>
    ) -> Binding<Bool> {
        Binding(get: { configuration[keyPath: keyPath] }, set: { value in
            var next = configuration
            next[keyPath: keyPath] = value
            store.updateConfiguration(extensionID: .screenTextCapture) { $0 = next.extensionValues }
        })
    }

    private func languagesBinding(_ configuration: ScreenTextCaptureConfiguration) -> Binding<String> {
        Binding(
            get: { configuration.recognition.recognitionLanguages.joined(separator: ", ") },
            set: { value in
                var next = configuration
                next.recognition.recognitionLanguages = Array(value
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .prefix(8))
                store.updateConfiguration(extensionID: .screenTextCapture) { $0 = next.extensionValues }
            }
        )
    }
}
