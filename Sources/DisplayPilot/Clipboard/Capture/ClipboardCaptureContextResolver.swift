import AppKit
import Foundation

@MainActor
final class ClipboardCaptureContextResolver: ClipboardCaptureContextResolving {
    private let settingsStore: DisplayPilotSettingsStore
    private let windowReader: any ClipboardWindowContextReading
    private let displayIdentifierResolver: any ClipboardDisplayIdentifying
    private let webSourceReader: any ClipboardWebSourceReading
    private let projectResolver: any ClipboardProjectResolving

    init(
        settingsStore: DisplayPilotSettingsStore,
        windowReader: any ClipboardWindowContextReading = NativeClipboardWindowContextReader(),
        displayIdentifierResolver: any ClipboardDisplayIdentifying = NativeClipboardDisplayIdentifierResolver(),
        projectResolver: any ClipboardProjectResolving = RuleBasedClipboardProjectResolver(),
        webSourceReader: any ClipboardWebSourceReading = NativeClipboardWebSourceReader()
    ) {
        self.settingsStore = settingsStore
        self.windowReader = windowReader
        self.displayIdentifierResolver = displayIdentifierResolver
        self.projectResolver = projectResolver
        self.webSourceReader = webSourceReader
    }

    func context(
        processIdentifier: Int32?,
        bundleIdentifier: String?
    ) async -> ClipboardCaptureContext {
        let workspace = activeWorkspace()
        let sourceWasFrontmost = processIdentifier != nil
            && NSWorkspace.shared.frontmostApplication?.processIdentifier == processIdentifier
        async let webURL = sourceWasFrontmost
            ? webSourceReader.webURL(processIdentifier: processIdentifier!) : nil
        let window: ClipboardWindowContextSnapshot? = if let processIdentifier {
            await windowReader.snapshot(processIdentifier: processIdentifier)
        } else {
            nil
        }
        let displayIdentifier = await displayIdentifierResolver.displayIdentifier(for: window?.frame)
        let project = projectResolver.projectContext(
            bundleIdentifier: bundleIdentifier,
            windowTitle: window?.title
        )
        let capturedWebURL = await webURL
        let sourceIsStillFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == processIdentifier
        return ClipboardCaptureContext(
            displayIdentifier: displayIdentifier,
            displayName: displayIdentifier.flatMap(displayName),
            workspaceIdentifier: workspace?.id,
            workspaceName: workspace?.name,
            projectIdentifier: project?.identifier,
            projectName: project?.name,
            webURL: sourceIsStillFrontmost ? capturedWebURL : nil
        )
    }

    private func activeWorkspace() -> (id: String, name: String)? {
        let settings = settingsStore.settings
        guard let identifier = settings.activeWorkspaceProfileID,
              let profile = settings.workspaceProfiles.first(where: { $0.id == identifier })
        else { return nil }
        return (identifier, profile.name)
    }

    private func displayName(for identifier: String) -> String? {
        let customName = settingsStore.settings.displayNamesByPersistentID[identifier]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let customName, !customName.isEmpty { return customName }
        if let screen = NSScreen.screens.first(where: { $0.displayPilotPersistentID == identifier }) {
            return screen.localizedName
        }
        return DisplayIdentity.identity(forPersistentID: identifier)?.name
    }
}

@MainActor
final class EmptyClipboardCaptureContextResolver: ClipboardCaptureContextResolving {
    func context(
        processIdentifier: Int32?,
        bundleIdentifier: String?
    ) async -> ClipboardCaptureContext {
        .empty
    }
}
