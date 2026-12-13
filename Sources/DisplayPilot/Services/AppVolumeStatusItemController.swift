import AppKit
import Combine
import SwiftUI

/// The mixer's own menu bar icon: one click shows the playing apps with their
/// sliders, without opening DisplayPilot's main popover or Settings.
@MainActor
final class AppVolumeStatusItemController: NSObject, NSPopoverDelegate {
    /// Kept alive for the app's lifetime, like the main status item.
    static var shared: AppVolumeStatusItemController?
    private let store: AppVolumeStore
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var cancellables: Set<AnyCancellable> = []

    init(store: AppVolumeStore) {
        self.store = store
        super.init()
        store.$settings
            .map(\.showsMenuBarItem)
            .combineLatest(store.settingsStore.$settings.map {
                $0.featureOverridesByID[DisplayPilotFeatureID.appVolume.rawValue]
            })
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            .store(in: &cancellables)
    }

    func refresh() {
        let shows = store.isAvailable && store.settings.showsMenuBarItem
        if shows, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = "de.vossmedien.DisplayPilot.appVolume"
            if let button = item.button {
                button.image = NSImage(
                    systemSymbolName: "slider.vertical.3",
                    accessibilityDescription: L10n.string("appVolume.title", "Lautstärke pro App")
                )
                button.toolTip = L10n.string("appVolume.title", "Lautstärke pro App")
                button.target = self
                button.action = #selector(togglePopover(_:))
            }
            statusItem = item
        } else if !shows, let item = statusItem {
            popover?.performClose(nil)
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if let popover, popover.isShown {
            popover.performClose(sender)
            return
        }
        let popover = self.popover ?? makePopover()
        self.popover = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func makePopover() -> NSPopover {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        let content = VStack(alignment: .leading, spacing: 10) {
            Label(L10n.string("appVolume.title", "Lautstärke pro App"), systemImage: "slider.vertical.3")
                .font(.headline)
            AppVolumeMixerView(store: store) {
                NSWorkspace.shared.open(URL(string: "displaypilot://settings/audio")!)
            }
        }
        .padding(14)
        .frame(width: 330, alignment: .topLeading)
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        return popover
    }
}
