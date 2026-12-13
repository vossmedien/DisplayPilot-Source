import SwiftUI

struct AutomationStaticActionDetail: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

struct AutomationSnapWindowActionPicker: View {
    let snapAction: WindowSnapAction
    let onChange: (WindowSnapAction) -> Void

    var body: some View {
        Picker(
            L10n.string("automation.action.snapFocusedWindow", "Fenster snappen"),
            selection: Binding(get: { snapAction }, set: { onChange($0) })
        ) {
            ForEach(WindowSnapAction.allCases) { action in
                Label(action.title, systemImage: action.symbolName).tag(action)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }
}

struct AutomationActionToggle: View {
    let title: String
    let isEnabled: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        Toggle(title, isOn: Binding(get: { isEnabled }, set: { onChange($0) }))
            .toggleStyle(.switch)
    }
}

struct AutomationCommandEditor: View {
    let command: AutomationCommand
    let isEnabled: Bool
    let onChange: (AutomationCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(L10n.string("automation.command.executable", "Programm")) {
                TextField(
                    "/usr/bin/open",
                    text: Binding(get: { command.executablePath }, set: { updateExecutable($0) })
                )
                .textFieldStyle(.roundedBorder)
            }

            LabeledContent(L10n.string("automation.command.arguments", "Argumente")) {
                TextField(
                    L10n.string("automation.command.arguments.placeholder", "Ein Argument pro Zeile"),
                    text: Binding(get: { command.arguments.joined(separator: "\n") }, set: { updateArguments($0) }),
                    axis: .vertical
                )
                .lineLimit(2...5)
                .textFieldStyle(.roundedBorder)
            }

            LabeledContent(L10n.string("automation.command.timeout", "Timeout")) {
                Stepper(
                    L10n.format("automation.command.seconds", "%.0f Sekunden", command.timeoutSeconds),
                    value: Binding(get: { command.timeoutSeconds }, set: { updateTimeout($0) }),
                    in: 1...AutomationCommandPolicy.maximumTimeoutSeconds,
                    step: 1
                )
            }

            if command.requiresReview {
                Label(
                    L10n.string(
                        "automation.command.legacyReview",
                        "Diese importierte Shell-Aktion wurde gesperrt und muss neu konfiguriert werden."
                    ),
                    systemImage: "exclamationmark.shield"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }

            if !isEnabled {
                Label(
                    L10n.string("automation.command.advancedRequired", "Befehlsaktionen benötigen den erweiterten Modus."),
                    systemImage: "lock"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .disabled(!isEnabled)
    }

    private func updateExecutable(_ value: String) {
        var updated = command
        updated.executablePath = value
        updated.requiresReview = false
        onChange(updated)
    }

    private func updateArguments(_ value: String) {
        var updated = command
        updated.arguments = value.isEmpty ? [] : value.components(separatedBy: .newlines)
        updated.requiresReview = false
        onChange(updated)
    }

    private func updateTimeout(_ value: Double) {
        var updated = command
        updated.timeoutSeconds = value
        updated.requiresReview = false
        onChange(updated)
    }
}
