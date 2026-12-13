struct AutomationShortcutConflict: Identifiable, Equatable, Sendable {
    let shortcut: AppHotKey
    let builtInActions: [HotKeyAction]
    let ruleIDs: [String]
    let ruleNames: [String]

    var id: String {
        "\(shortcut.modifiers)-\(shortcut.keyCode)"
    }

    var sourceCount: Int {
        builtInActions.count + ruleIDs.count
    }
}
