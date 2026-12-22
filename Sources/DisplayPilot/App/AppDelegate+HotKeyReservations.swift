import Foundation

extension AppDelegate {
    func extensionReservedShortcuts() -> Set<AppHotKey> {
        var result = Set(activeBuiltInHotKeys().map(\.shortcut))
        let settings = container.settingsStore.settings
        if isCoreFeatureEnabled(.windowSwitcher) {
            result.formUnion(settings.windowSwitcher.enabledShortcuts.map(\.shortcut))
        }
        if isCoreFeatureEnabled(.clipboardShelf) {
            result.insert(settings.clipboard.shelfHotKey)
        }
        let screenshotState = settings.extensions.state(for: .screenshotClipper)
        if isExtensionFeatureEnabled(.screenshotClipper),
           ScreenshotClipperConfiguration(
               configuration: screenshotState.configuration
           ).replacesSystemScreenshotShortcuts {
            result.formUnion(ScreenshotShortcutOverrideAction.allCases.map(\.shortcut))
        }
        if isCoreFeatureEnabled(.automation) {
            let automationEntries = automationStore.registrableShortcutRules(
                builtInHotKeys: activeBuiltInHotKeys()
            )
            result.formUnion(automationEntries.map(\.shortcut))
        }
        return result
    }

    func activeBuiltInHotKeys() -> [(action: HotKeyAction, shortcut: AppHotKey)] {
        hotKeyStore.shortcutsByAction.filter { entry in
            guard !entry.shortcut.isUnassigned else { return false }
            return switch entry.action {
            case .displayToggle, .brightnessReset, .displayArrangement:
                isCoreFeatureEnabled(.displayControl)
            case .snapHUD:
                isCoreFeatureEnabled(.windowSnapHUD)
            case .presentationMode:
                isCoreFeatureEnabled(.privacyGuard)
            case .commandPalette:
                isCoreFeatureEnabled(.commandPalette)
            case .quickPanel:
                isCoreFeatureEnabled(.quickPanel) &&
                    container.settingsStore.settings.commandPalette.isQuickPanelEnabled
            case .switchAudioOutput, .toggleMicrophoneMute, .pastePlainText:
                true
            }
        }
    }
}
