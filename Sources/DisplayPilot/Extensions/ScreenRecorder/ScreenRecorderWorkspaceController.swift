import AppKit
import SwiftUI

@MainActor
final class ScreenRecorderWorkspaceController: NSObject, NSWindowDelegate {
    let store: RecorderWorkspaceStore
    private var window: NSWindow?
    private var hudController: RecorderHUDController!

    init(
        settingsStore: DisplayPilotSettingsStore,
        selectionCoordinator: ScreenSelectionCoordinator,
        projectLibrary: RecorderProjectLibrary = RecorderProjectLibrary()
    ) {
        store = RecorderWorkspaceStore(
            settingsStore: settingsStore,
            selectionCoordinator: selectionCoordinator,
            projectLibrary: projectLibrary
        )
        super.init()
        hudController = RecorderHUDController(store: store)
    }

    func prepare() {
        // Recovery is reconciled at launch, but no project or proxy is opened
        // before the recorder window is shown.
        Task { [store] in await store.loadProjectsAndRecovery(selectsProject: false) }
    }

    func show(section: RecorderWorkspaceSection = .record) {
        store.navigate(to: section)
        store.previewStore.setActive(true)
        // ScreenCaptureKit's system content picker is owned by Control Center
        // and is not presented reliably for a UIElement/accessory process on
        // current macOS releases. Promote only while the recorder workspace is
        // visible; the rest of DisplayPilot remains a menu-bar application.
        NSApp.setActivationPolicy(.regular)
        if window == nil { window = makeWindow() }
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func showDefaultWorkspace() {
        show(section: .record)
    }

    func beginNewRecording() {
        store.resetForNewRecording()
        show(section: .record)
    }

    func stopRecording() async throws {
        try await store.stopRecording()
    }

    func pauseOrResumeRecording() async {
        await store.pauseOrResume()
    }

    func extensionWasDisabled() async {
        let canClose = await store.prepareForExtensionStop()
        hudController.close()
        if canClose {
            window?.close()
        } else {
            show(section: .editor)
        }
    }

    func prepareForApplicationTermination() async -> Bool {
        let canTerminate = await store.prepareForExtensionStop()
        if !canTerminate { show(section: .editor) }
        return canTerminate
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        closing.contentViewController = nil
        closing.delegate = nil
        window = nil
        // Releases the player and decoders; the editor keeps its edits.
        store.previewStore.setActive(false)
        NSApp.setActivationPolicy(.accessory)
    }

    private func makeWindow() -> NSWindow {
        let hostingController = NSHostingController(rootView: RecorderWorkspaceView(store: store))
        let window = NSWindow(contentViewController: hostingController)
        window.identifier = NSUserInterfaceItemIdentifier("displaypilot-screen-recorder-workspace")
        window.title = L10n.string("recorder.workspace.title", "DisplayPilot Recorder")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 1_180, height: 760))
        window.minSize = NSSize(width: 920, height: 620)
        window.center()
        return window
    }
}
