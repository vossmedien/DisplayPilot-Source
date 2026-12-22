import AppKit
import Combine
import CoreGraphics

extension FocusedMediaKeyService {
    func observeRoutingChanges() {
        guard let dimmingStore, let inputSwitchStore, let hardwareStore else { return }
        Publishers.MergeMany([
            dimmingStore.objectWillChange,
            inputSwitchStore.objectWillChange,
            hardwareStore.objectWillChange,
            dimmingStore.settingsStore.objectWillChange
        ])
        .sink { [weak self] _ in self?.scheduleRoutingRefresh() }
        .store(in: &cancellables)
        NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleRoutingRefresh()
                }
            }
            .store(in: &cancellables)
    }

    private func scheduleRoutingRefresh() {
        guard eventTap != nil, routingRefreshTask == nil else { return }
        // objectWillChange precedes the new value. Coalesce updates and read
        // the completed store state on the next main-actor turn.
        routingRefreshTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            self.routingRefreshTask = nil
            self.refreshRoutingSnapshot()
        }
    }

    func refreshRoutingSnapshot() {
        guard eventTap != nil else { return }
        var snapshot = makeRoutingSnapshot()
        if let previous = routingState.snapshot(), previous.displays != snapshot.displays {
            generation &+= 1
            snapshot = MediaKeyRoutingSnapshot(generation: generation, displays: snapshot.displays)
        }
        routingState.replace(with: snapshot)
    }

    func makeRoutingSnapshot() -> MediaKeyRoutingSnapshot {
        let brightnessEnabled = brightnessFeatureAccessProvider()
            && dimmingStore?.followsFocusedDisplayForBrightnessKeys == true
            && dimmingStore?.hasDisplayControlAccess == true
        let volumeEnabled = volumeFeatureAccessProvider()
            && inputSwitchStore?.followsFocusedDisplayForVolumeKeys == true
            && inputSwitchStore?.isSessionSecuritySuspended == false
            && dimmingStore?.hasDisplayControlAccess == true
        let routes = (dimmingStore?.displays ?? []).map { display in
            let geometry = displayGeometry(display.id)
            var interceptsVolume = false
            var interceptsMute = false
            if volumeEnabled, !display.isBuiltIn, let inputSwitchStore, let hardwareStore {
                // Routing needs backend capability, not an audio-device read.
                let control = DisplayVolumeControl.resolve(
                    usesWebOS: inputSwitchStore.usesWebOSVolume(for: display),
                    webOSVolume: nil,
                    webOSMuted: nil,
                    ddcControls: hardwareStore.ddcControls(for: display)
                )
                switch control.backend {
                case .webOS:
                    interceptsVolume = true
                    interceptsMute = true
                case .ddc:
                    interceptsVolume = hardwareStore.hasDisplayControlAccess
                case .system, .unavailable:
                    break
                }
            }
            return MediaKeyRoutingSnapshot.Display(
                id: display.id,
                bounds: geometry.bounds,
                isBuiltIn: display.isBuiltIn,
                isActive: geometry.isActive,
                interceptsBrightness: brightnessEnabled && !display.isBuiltIn,
                interceptsVolume: interceptsVolume,
                interceptsMute: interceptsMute,
                audioOutputUIDPrefix: display.vendorID.flatMap { vendorID in
                    display.productID.map {
                        DisplayAudioOutputIdentity.uidPrefix(vendorID: vendorID, productID: $0)
                    }
                }
            )
        }
        return MediaKeyRoutingSnapshot(generation: generation, displays: routes)
    }

    func perform(_ press: MediaKeyPress, for displayID: UInt32?, intercepted: Bool, generation request: UInt64) {
        guard eventTap != nil, generation == request else { return }
        let current = makeRoutingSnapshot()
        let focusedID = current.displays.first(where: { $0.id == displayID && $0.isActive })?.id
        if let dimmingStore, dimmingStore.hasDisplayControlAccess, dimmingStore.focusedDisplayID != focusedID {
            dimmingStore.focusedDisplayID = focusedID
        }
        if intercepted {
            guard let displayID, current.permits(press, for: displayID) else { return }
            switch press {
            case .brightness(let direction):
                _ = dimmingStore?.adjustDisplayBrightness(direction: direction, for: displayID)
            case .volume(let command):
                guard let display = dimmingStore?.displays.first(where: { $0.id == displayID }) else { return }
                _ = inputSwitchStore?.adjustFocusedDisplayVolume(
                    command: command, for: display, hardwareStore: hardwareStore
                )
            }
        } else {
            switch press {
            case .brightness:
                dimmingStore?.refreshBrightnessAfterSystemKey { [weak self] in
                    self?.eventTap != nil && self?.generation == request
                }
            case .volume(let command):
                guard volumeFeatureAccessProvider(),
                      inputSwitchStore?.followsFocusedDisplayForVolumeKeys == true else { return }
                let display = dimmingStore?.displays.first(where: { $0.id == displayID })
                _ = inputSwitchStore?.focusedVolumeKeyHandling(
                    command: command, for: display, hardwareStore: hardwareStore
                )
            }
        }
    }
}
