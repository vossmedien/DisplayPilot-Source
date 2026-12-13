import AppKit
import Combine
import SwiftUI

@MainActor
final class ProjectWorkflowCoordinator: NSObject, NSWindowDelegate {
    static let shared = ProjectWorkflowCoordinator()
    let store = ProjectWorkflowStore()
    private var window: NSWindow?
    private var profileSubscription: AnyCancellable?
    private var collectionSubscription: AnyCancellable?

    func configure(profileStore: WorkspaceProfileStore, clipboardStore: ClipboardLibraryStore, accessProvider: @escaping @MainActor () -> Bool) {
        store.configure(
            workspaceProfiles: profileStore.profiles, featureAccessProvider: accessProvider,
            sceneApplying: { profile in
                let result = await DisplayPilotActionRuntime.shared.executeAwaitingCompletion(.applyWorkspace(profileID: profile.id))
                guard result.succeeded else { throw ProjectWorkspaceError(message: result.message) }
            }
        )
        profileSubscription = profileStore.$profiles.sink { [weak store] profiles in
            store?.updateWorkspaceProfiles(profiles)
        }
        collectionSubscription = clipboardStore.$collections.sink { [weak store] collections in
            store?.clipboardCollections = collections
            if !collections.contains(where: { $0.id == store?.selectedClipboardCollectionID }) {
                store?.selectedClipboardCollectionID = nil
            }
        }
    }

    @discardableResult func present() -> Bool {
        guard store.hasProjectAccess else { return false }
        if let window { NSApp.activate(); window.makeKeyAndOrderFront(nil); return true }
        let window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 690, height: 700),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
        )
        window.title = L10n.string("project.workflow.new", "Neues Projekt")
        window.minSize = .init(width: 560, height: 460)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: ProjectWorkflowCreationView(store: store).formStyle(.grouped))
        self.window = window
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        return true
    }

    func close() {
        store.cancelCurrentOperation()
        window?.close()
        window?.contentView = nil
        window = nil
    }

    func windowWillClose(_ notification: Notification) { store.cancelCurrentOperation() }
    func revalidateAccess() { if !store.hasProjectAccess { close() } }
}

private struct ProjectWorkspaceError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
