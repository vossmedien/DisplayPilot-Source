import Foundation
import SwiftUI

struct WorkspaceSceneSettingsEditor: View {
    @ObservedObject var profileStore: WorkspaceProfileStore
    let profile: WorkspaceProfile
    let menuBarConfiguration: MenuBarControlSettings
    let clipboardRules: [ClipboardAppRule]
    let panelService: WorkspaceProfilePanelService

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 14) {
                launchItems
                applicationActions
                environmentRules
                WorkspaceSceneAppVolumeEditor(commands: sceneBinding(\.appVolumeCommands))
                handoffs
            }
            .padding(.top, 8)
        } label: {
            Label(L10n.string("workspace.scene.title", "Apps, Inhalte und Arbeitskontext"), systemImage: "sparkles.rectangle.stack")
                .font(.subheadline.weight(.semibold))
        }
    }

    private var launchItems: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("workspace.scene.open", "Beim Anwenden öffnen"))
                .font(.subheadline.weight(.semibold))
            ForEach(profile.scene.launchItems) { item in
                launchItemRow(item)
            }
            Menu {
                Button(L10n.string("workspace.scene.application", "App …")) { addApplication() }
                Button(L10n.string("workspace.scene.file", "Datei …")) { addPath(kind: .file) }
                Button(L10n.string("workspace.scene.folder", "Ordner …")) { addPath(kind: .folder) }
                Button(L10n.string("workspace.scene.url", "Webadresse")) { addURL() }
            } label: {
                Label(L10n.string("workspace.scene.addTarget", "Ziel hinzufügen"), systemImage: "plus")
            }
            .buttonStyle(.glass)
        }
    }

    private func launchItemRow(_ item: WorkspaceLaunchItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Toggle("", isOn: launchBinding(item.id, \.isEnabled, fallback: item.isEnabled))
                    .labelsHidden()
                    .accessibilityLabel(L10n.string("workspace.scene.targetEnabled", "Ziel in Szene verwenden"))
                Picker("", selection: launchBinding(item.id, \.kind, fallback: item.kind)) {
                    ForEach(WorkspaceLaunchItemKind.allCases) { kind in Text(kind.title).tag(kind) }
                }
                .labelsHidden()
                .accessibilityLabel(L10n.string("workspace.scene.targetKind", "Zieltyp"))
                .frame(width: 105)
                TextField(L10n.string("workspace.scene.name", "Name"), text: launchBinding(item.id, \.title, fallback: item.title))
                Spacer(minLength: 0)
                Button(role: .destructive) { removeLaunchItem(item.id) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.string("workspace.scene.removeTarget", "Ziel entfernen"))
            }
            TextField(L10n.string("workspace.scene.target", "Ziel"), text: launchBinding(item.id, \.target, fallback: item.target))
                .textFieldStyle(.roundedBorder)
            if item.kind == .file {
                TextField(
                    L10n.string("workspace.scene.openWith", "Öffnen mit Bundle-ID (optional)"),
                    text: optionalLaunchString(item.id, \.preferredApplicationBundleIdentifier)
                )
                .textFieldStyle(.roundedBorder)
                .accessibilityHint(L10n.string("workspace.scene.openWithHint", "Öffnet die Datei gezielt mit dieser App statt mit der macOS-Standard-App."))
            }
        }
    }

    private var applicationActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("workspace.scene.appActions", "Apps am Ende ausblenden oder sicher beenden"))
                .font(.subheadline.weight(.semibold))
            Text(L10n.string("workspace.scene.quitSafety", "Beenden ist separat zu bestätigen und wird bei ungespeicherten oder nicht prüfbaren Dokumenten blockiert."))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(profile.scene.applicationActions) { action in
                appActionRow(action)
            }
            Button { addApplicationAction() } label: {
                Label(L10n.string("workspace.scene.addAppAction", "App-Aktion hinzufügen"), systemImage: "plus")
            }
            .buttonStyle(.glass)
        }
    }

    private func appActionRow(_ action: WorkspaceApplicationAction) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Toggle("", isOn: actionBinding(action.id, \.isEnabled, fallback: action.isEnabled))
                    .labelsHidden()
                    .accessibilityLabel(L10n.string("workspace.scene.appActionEnabled", "App-Aktion in Szene verwenden"))
                Picker("", selection: actionBinding(action.id, \.kind, fallback: action.kind)) {
                    Text(L10n.string("workspace.scene.hide", "Ausblenden")).tag(WorkspaceApplicationActionKind.hide)
                    Text(L10n.string("workspace.scene.safeQuit", "Sicher beenden")).tag(WorkspaceApplicationActionKind.safelyQuit)
                }
                .labelsHidden()
                .accessibilityLabel(L10n.string("workspace.scene.appActionKind", "Art der App-Aktion"))
                .frame(width: 130)
                Spacer(minLength: 0)
                Button(role: .destructive) { removeApplicationAction(action.id) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.string("workspace.scene.removeAppAction", "App-Aktion entfernen"))
            }
            HStack(spacing: 8) {
                TextField(L10n.string("workspace.scene.name", "Name"), text: actionBinding(action.id, \.displayName, fallback: action.displayName))
                TextField(L10n.string("workspace.scene.appIdentifier", "App-Kennung"), text: actionBinding(action.id, \.bundleIdentifier, fallback: action.bundleIdentifier))
            }
        }
    }

    private var environmentRules: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("workspace.scene.environment", "Arbeitsumgebung"))
                .font(.subheadline.weight(.semibold))
            Toggle(L10n.string("workspace.scene.menuProfile", "Aktuelles Menüleisten-Profil speichern"), isOn: Binding(
                get: { profile.scene.menuBarConfiguration != nil },
                set: { enabled in updateScene { $0.menuBarConfiguration = enabled ? menuBarConfiguration : nil } }
            ))
            Toggle(L10n.string("workspace.scene.clipboardRules", "Aktuelle Clipboard-App-Regeln speichern"), isOn: Binding(
                get: { profile.scene.clipboardAppRules != nil },
                set: { enabled in updateScene { $0.clipboardAppRules = enabled ? clipboardRules : nil } }
            ))
            Picker(L10n.string("workspace.scene.presentation", "Presentation Mode"), selection: sceneBinding(\.presentationPreference)) {
                Text(L10n.string("workspace.builder.notChanged", "Wird nicht geändert")).tag(WorkspacePresentationPreference.unchanged)
                Text(L10n.string("workspace.scene.presentationOff", "Deaktivieren")).tag(WorkspacePresentationPreference.deactivate)
                Text(L10n.string("workspace.scene.presentationOn", "Aktivieren")).tag(WorkspacePresentationPreference.activate)
            }
            if profile.scene.presentationPreference == .activate {
                Stepper(value: presentationMinutes, in: 1...480, step: 5) {
                    Text(WorkspaceSceneCopy.count(
                        "workspace.scene.presentationDuration",
                        value: Int(presentationMinutes.wrappedValue),
                        one: "Dauer: %d Minute",
                        other: "Dauer: %d Minuten"
                    ))
                }
            }
        }
    }

    private var handoffs: some View {
        DisclosureGroup(L10n.string("workspace.scene.compatibilityDiagnostics", "Kompatibilitätsdiagnose")) {
            VStack(alignment: .leading, spacing: 8) {
                TextField(L10n.string("workspace.scene.focusHandoffName", "Importierter Fokus-Handoff"), text: optionalSceneString(\.focusShortcutName))
                TextField(L10n.string("workspace.scene.audioIdentifier", "Importierte Audio-Gerätekennung"), text: optionalSceneString(\.audioOutputDeviceUID))
                Text(L10n.string(
                    "workspace.scene.handoffHint",
                    "Diese importierten Handoffs bleiben erhalten, werden aber nicht ausgeführt, solange ihr Ergebnis nicht sicher geprüft und wiederhergestellt werden kann."
                ))
                .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 6)
        }
    }

    private var presentationMinutes: Binding<Double> {
        Binding(
            get: { (profile.scene.presentationDuration ?? 60 * 60) / 60 },
            set: { value in updateScene { $0.presentationDuration = value * 60 } }
        )
    }

    private func sceneBinding<Value>(_ keyPath: WritableKeyPath<WorkspaceSceneSettings, Value>) -> Binding<Value> {
        Binding(get: { profile.scene[keyPath: keyPath] }, set: { value in updateScene { $0[keyPath: keyPath] = value } })
    }

    private func optionalSceneString(_ keyPath: WritableKeyPath<WorkspaceSceneSettings, String?>) -> Binding<String> {
        Binding(get: { profile.scene[keyPath: keyPath] ?? "" }, set: { value in updateScene { $0[keyPath: keyPath] = value } })
    }

    private func launchBinding<Value>(_ id: String, _ keyPath: WritableKeyPath<WorkspaceLaunchItem, Value>, fallback: Value) -> Binding<Value> {
        Binding(get: { profile.scene.launchItems.first(where: { $0.id == id })?[keyPath: keyPath] ?? fallback }, set: { value in
            updateScene { scene in
                guard let index = scene.launchItems.firstIndex(where: { $0.id == id }) else { return }
                scene.launchItems[index][keyPath: keyPath] = value
            }
        })
    }

    private func actionBinding<Value>(_ id: String, _ keyPath: WritableKeyPath<WorkspaceApplicationAction, Value>, fallback: Value) -> Binding<Value> {
        Binding(get: { profile.scene.applicationActions.first(where: { $0.id == id })?[keyPath: keyPath] ?? fallback }, set: { value in
            updateScene { scene in
                guard let index = scene.applicationActions.firstIndex(where: { $0.id == id }) else { return }
                scene.applicationActions[index][keyPath: keyPath] = value
            }
        })
    }

    private func optionalLaunchString(
        _ id: String,
        _ keyPath: WritableKeyPath<WorkspaceLaunchItem, String?>
    ) -> Binding<String> {
        Binding(
            get: { profile.scene.launchItems.first(where: { $0.id == id })?[keyPath: keyPath] ?? "" },
            set: { value in
                updateScene { scene in
                    guard let index = scene.launchItems.firstIndex(where: { $0.id == id }) else { return }
                    scene.launchItems[index][keyPath: keyPath] = value.isEmpty ? nil : value
                }
            }
        )
    }

    private func updateScene(_ update: (inout WorkspaceSceneSettings) -> Void) {
        profileStore.updateSelectedProfile { update(&$0.scene) }
    }

    private func addApplication() {
        guard let url = panelService.applicationURL(), let identifier = Bundle(url: url)?.bundleIdentifier else { return }
        appendLaunchItem(WorkspaceLaunchItem(kind: .application, target: identifier, title: url.deletingPathExtension().lastPathComponent))
    }

    private func addPath(kind: WorkspaceLaunchItemKind) {
        guard let url = panelService.launchTargetURL(choosesDirectory: kind == .folder) else { return }
        appendLaunchItem(WorkspaceLaunchItem(kind: kind, target: url.path, title: url.lastPathComponent))
    }

    private func addURL() {
        appendLaunchItem(WorkspaceLaunchItem(
            kind: .url,
            target: "https://",
            title: L10n.string("workspace.scene.web", "Web")
        ))
    }
    private func appendLaunchItem(_ item: WorkspaceLaunchItem) { updateScene { $0.launchItems.append(item) } }
    private func removeLaunchItem(_ id: String) { updateScene { $0.launchItems.removeAll { $0.id == id } } }
    private func addApplicationAction() {
        updateScene { $0.applicationActions.append(WorkspaceApplicationAction(bundleIdentifier: "com.apple.TextEdit", displayName: "TextEdit", kind: .hide)) }
    }
    private func removeApplicationAction(_ id: String) { updateScene { $0.applicationActions.removeAll { $0.id == id } } }
}
