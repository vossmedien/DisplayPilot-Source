import Foundation

extension AppDelegate {
    /// Called from `configureHotKeys`, which already checked the session gate.
    func configureQuickActionHotKeys() {
        let active = activeBuiltInHotKeys().filter { HotKeyAction.quickActionShortcuts.contains($0.action) }
        for (index, entry) in active.enumerated() {
            let action = entry.action
            let descriptor = HotKeyService.Descriptor(shortcut: entry.shortcut, identifier: UInt32(8 + index))
            let service = makeQuickActionHotKey(descriptor) { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    self?.performQuickActionHotKey(action)
                }
            }
            do {
                try service.register()
                quickActionHotKeyServices.append(service)
            } catch {
                let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                logger.error("Quick action hotkey registration failed: \(redactedError, privacy: .public)")
            }
        }
    }

    func unregisterQuickActionHotKeys() {
        quickActionHotKeyServices.forEach { $0.unregister() }
        quickActionHotKeyServices.removeAll()
    }

    func performQuickActionHotKey(_ action: HotKeyAction) {
        guard allowsSessionSensitiveActions,
              activeBuiltInHotKeys().contains(where: { $0.action == action }) else { return }
        switch action {
        case .switchAudioOutput:
            quickActions.outputSwitcher.switchToNext()
        case .toggleMicrophoneMute:
            quickActions.microphone.toggle()
        case .pastePlainText:
            pasteWithoutFormatting()
        default:
            return
        }
        automationEventRouter?.handle(.hotKey(action))
    }

    private func pasteWithoutFormatting() {
        // A running paste stack takes over every plain ⌘V.
        if case .ready = container.clipboardSequentialPasteCoordinator.state {
            return quickActions.plainTextPaste.reportBlockedByPasteStack()
        }
        Task { [weak self] in
            await self?.quickActions.plainTextPaste.paste { [weak self] in
                self?.allowsSessionSensitiveActions == true
            }
        }
    }
}
