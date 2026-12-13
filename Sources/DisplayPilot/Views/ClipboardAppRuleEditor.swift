import SwiftUI

struct ClipboardAppRuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rule: ClipboardAppRule
    let isCleanURLFeatureEnabled: Bool
    let save: (ClipboardAppRule) -> Void

    init(
        rule: ClipboardAppRule,
        isCleanURLFeatureEnabled: Bool,
        save: @escaping (ClipboardAppRule) -> Void
    ) {
        _rule = State(initialValue: rule)
        self.isCleanURLFeatureEnabled = isCleanURLFeatureEnabled
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.string("clipboard.appRule.editor.title", "App-Regel"))
                .font(.title3.weight(.semibold))
            Form {
                TextField(L10n.string("common.name", "Name"), text: $rule.displayName)
                TextField("Bundle ID", text: $rule.bundleIdentifier)
                    .textContentType(.none)

                Section(L10n.string("clipboard.appRule.editor.capture", "Erfassung")) {
                    Toggle(
                        L10n.string("clipboard.appRule.editor.history", "Einträge aus dieser App im Verlauf speichern"),
                        isOn: $rule.capturesHistory
                    )
                    Toggle(
                        L10n.string("clipboard.appRule.editor.ocr", "Lokale OCR für Bilder aus dieser App erlauben"),
                        isOn: $rule.allowsOCR
                    )
                    .disabled(!rule.capturesHistory)
                }

                Section(L10n.string("clipboard.appRule.editor.destination", "In dieser App")) {
                    Toggle(
                        L10n.string("clipboard.appRule.editor.shelfShortcut", "Shelf-Shortcut in dieser App erlauben"),
                        isOn: $rule.allowsShelfShortcut
                    )
                    Toggle(
                        L10n.string("clipboard.appRule.editor.expansion", "Texterweiterung erlauben"),
                        isOn: $rule.allowsTextExpansion
                    )
                    Picker(
                        L10n.string("clipboard.appRule.editor.pasteMode", "Einfügemodus"),
                        selection: $rule.pasteMode
                    ) {
                        Text(L10n.string("clipboard.appRule.paste.inherit", "Standard")).tag(ClipboardAppPasteMode.inherit)
                        Text(L10n.string("clipboard.appRule.paste.rich", "Formatiert")).tag(ClipboardAppPasteMode.preserveFormatting)
                        Text(L10n.string("clipboard.appRule.paste.plain", "Reiner Text")).tag(ClipboardAppPasteMode.plainText)
                        Text(L10n.string("clipboard.appRule.paste.copyOnly", "Nur kopieren")).tag(ClipboardAppPasteMode.copyOnly)
                    }
                }

                Section(L10n.string("clipboard.appRule.editor.smartPaste", "Smart Paste")) {
                    Toggle(
                        L10n.string("clipboard.appRule.editor.smartPasteAllowed", "Smart Paste erlauben"),
                        isOn: $rule.allowsSmartPaste
                    )
                    Toggle(
                        L10n.string("clipboard.appRule.editor.smartPasteNever", "Inhalte dieser App nie verarbeiten"),
                        isOn: $rule.neverProcessesSmartPaste
                    )
                    Toggle(
                        L10n.string("clipboard.appRule.editor.smartPasteModel", "Lokale Modellverarbeitung erlauben"),
                        isOn: $rule.allowsSmartPasteLocalModel
                    )
                    .disabled(!rule.allowsSmartPaste || rule.neverProcessesSmartPaste)
                    Toggle(
                        L10n.string("clipboard.appRule.editor.smartPastePreview", "Immer Vorschau zeigen"),
                        isOn: $rule.smartPasteAlwaysShowsPreview
                    )
                    .disabled(!rule.allowsSmartPaste || rule.neverProcessesSmartPaste)
                    Picker(
                        L10n.string("clipboard.appRule.editor.smartPasteFormat", "Standardformat"),
                        selection: $rule.smartPasteDefaultFormat
                    ) {
                        ForEach(displayedSmartPasteFormats) { format in
                            Text(format.localizedTitle).tag(format)
                                .disabled(format == .cleanURL && !isCleanURLFeatureEnabled)
                        }
                    }
                    .disabled(!rule.allowsSmartPaste || rule.neverProcessesSmartPaste)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) { dismiss() }
                Button(L10n.string("common.save", "Speichern")) {
                    guard let normalized = rule.normalized() else { return }
                    save(normalized)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(rule.normalized() == nil)
            }
        }
        .padding(20)
        .frame(width: 600, height: 700)
    }

    private var displayedSmartPasteFormats: [SmartPasteFormat] {
        SmartPasteFormat.allCases.filter { format in
            format != .cleanURL
                || isCleanURLFeatureEnabled
                || rule.smartPasteDefaultFormat == .cleanURL
        }
    }
}
