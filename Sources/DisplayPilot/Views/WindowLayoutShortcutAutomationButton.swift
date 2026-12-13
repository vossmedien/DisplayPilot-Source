import SwiftUI

struct WindowLayoutShortcutAutomationButton: View {
    let snapshot: WindowLayoutSnapshot
    @ObservedObject var automationStore: AutomationStore

    var body: some View {
        Button {
            automationStore.addWindowLayoutRestoreShortcutTemplate(for: snapshot)
        } label: {
            Label(
                L10n.string("windows.layout.shortcut", "Shortcut-Automation erstellen"),
                systemImage: "keyboard.badge.plus"
            )
        }
        .buttonStyle(.glass)
        .help(L10n.string(
            "windows.layout.shortcut.help",
            "Erstellt eine deaktivierte Shortcut-Automation, die dieses Fensterlayout wiederherstellt."
        ))
    }
}
