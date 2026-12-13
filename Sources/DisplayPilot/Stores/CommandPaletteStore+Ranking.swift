import AppKit
import Combine
import Foundation


@MainActor
extension CommandPaletteStore {
    func recordUse(_ commandID: String) {
        settingsStore.updateCommandPaletteSettings { settings in
            let previousCount = settings.recentEntries.first(where: { $0.commandID == commandID })?.useCount ?? 0
            settings.recentEntries.removeAll { $0.commandID == commandID }
            settings.recentEntries.insert(CommandPaletteRecentEntry(
                commandID: commandID,
                useCount: previousCount + 1
            ), at: 0)
        }
        objectWillChange.send()
    }

    func rank(_ command: DisplayPilotCommand, query: String) -> (Int, Int, Int, Int, Int, String) {
        let settings = settingsStore.settings.commandPalette
        let favoriteRank = settings.favoriteCommandIDs.contains(command.id) ? 0 : 1
        let matchRank: Int
        if query.isEmpty { matchRank = 0 }
        else if command.title.foldedForPalette.hasPrefix(query) { matchRank = 0 }
        else if command.searchableText.contains(query) { matchRank = 1 }
        else { matchRank = 2 }
        let contextRank = contextualRank(command)
        let recent = settings.recentEntries.first(where: { $0.commandID == command.id })
        let useRank = -(recent?.useCount ?? 0)
        let recencyRank = settings.recentEntries.firstIndex(where: { $0.commandID == command.id }) ?? Int.max
        return (favoriteRank, matchRank, contextRank, useRank, recencyRank, command.title)
    }

    func contextualRank(_ command: DisplayPilotCommand) -> Int {
        let identifier = targetApplication?.bundleIdentifier.lowercased()
            ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased()
            ?? ""
        let textContext = identifier.contains("terminal") || identifier.contains("mail") ||
            identifier.contains("safari") || identifier.contains("chrome") || identifier.contains("arc") ||
            identifier.contains("textedit") || identifier.contains("jetbrains") || identifier.contains("xcode")
        if textContext && command.group == .clipboard { return 0 }
        if command.group == .windows { return 1 }
        return 2
    }
}
