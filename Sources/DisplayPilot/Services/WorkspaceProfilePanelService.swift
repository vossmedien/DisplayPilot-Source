import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
struct WorkspaceProfilePanelService {
    func applicationURL() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    func launchTargetURL(choosesDirectory: Bool) -> URL? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = choosesDirectory
        panel.canChooseFiles = !choosesDirectory
        return panel.runModal() == .OK ? panel.url : nil
    }

    func exportURL() -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DisplayPilot-Workspace-Profile.json"
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }

    func importURL() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }
}
