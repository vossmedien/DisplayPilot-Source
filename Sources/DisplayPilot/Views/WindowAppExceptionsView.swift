import AppKit
import SwiftUI

struct WindowAppExceptionsView: View {
    @Binding var options: WindowAppExceptions
    @State private var feedback: String?

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Toggle(L10n.string("appPause.full", "Im macOS-Vollbild pausieren"), isOn: $options.pauseInFullscreen)
                    Spacer()
                    Button(L10n.string("appPause.add", "App hinzufügen …"), action: addApp)
                        .accessibilityIdentifier("window-exceptions-add")
                }
                Text(L10n.string("appPause.detail", "Gaming-Modus und Vollbild pausieren Fenstergesten und globale DisplayPilot-Kurzbefehle. Beim App-Wechsel gelten wieder deine Einstellungen."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let feedback { Text(feedback).font(.caption).foregroundStyle(.secondary) }
                ForEach($options.rules) { $rule in
                    Divider()
                    WindowAppRuleRow(rule: $rule) { id in
                        options.rules.removeAll { $0.id == id }
                        feedback = nil
                    }
                }
            }
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(.top, 6)
        } label: {
            Label(L10n.string("appPause.title", "App-Ausnahmen & Gaming-Modus"), systemImage: "gamecontroller")
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityIdentifier("window-exceptions-disclosure")
    }

    private func addApp() {
        guard let url = WorkspaceProfilePanelService().applicationURL() else { return }
        guard let id = Bundle(url: url)?.bundleIdentifier, !id.isEmpty, id != Bundle.main.bundleIdentifier else {
            feedback = L10n.string("appPause.invalid", "Wähle eine andere App mit gültiger App-Kennung.")
            return
        }
        guard options.rule(for: id).id.isEmpty else {
            feedback = L10n.string("appPause.duplicate", "Diese App ist bereits in der Liste.")
            return
        }
        options.rules.append(WindowAppRule(id: id, edges: true))
        feedback = nil
    }
}

private struct WindowAppRuleRow: View {
    @Binding var rule: WindowAppRule
    let remove: (String) -> Void
    @State private var name: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AppIconView(bundleIdentifier: rule.id, size: 26)
                Text(name ?? rule.id).lineLimit(1).help(rule.id)
                Spacer()
                Toggle(L10n.string("appPause.gaming", "Gaming-Modus"), isOn: $rule.gaming)
                    .toggleStyle(.switch).controlSize(.small)
                Button(role: .destructive) { remove(rule.id) } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L10n.format("appPause.remove", "Ausnahme für %@ entfernen", name ?? rule.id))
            }
            if !rule.gaming {
                Text(L10n.string("appPause.choose", "In dieser App pausieren"))
                    .font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), alignment: .leading)], alignment: .leading) {
                    Toggle(L10n.string("appPause.edge", "Randzonen"), isOn: $rule.edges)
                    Toggle(L10n.string("appPause.shake", "Schütteln"), isOn: $rule.shake)
                    Toggle(L10n.string("appPause.group", "Gruppieren"), isOn: $rule.groups)
                    Toggle(L10n.string("appPause.click", "Titelleistenklick"), isOn: $rule.titleClick)
                    Toggle(L10n.string("appPause.keys", "Kurzbefehle"), isOn: $rule.shortcuts)
                }
                .toggleStyle(.checkbox)
            }
        }
        .task(id: rule.id) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: rule.id) {
                name = url.deletingPathExtension().lastPathComponent
            }
        }
    }
}
