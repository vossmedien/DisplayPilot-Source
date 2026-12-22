import AppKit
import Combine
import CoreGraphics

@MainActor
final class FocusedMediaKeyService {
    weak var dimmingStore: DimmingStore?
    weak var inputSwitchStore: InputSwitchStore?
    weak var hardwareStore: DisplayHardwareStore?
    weak var multiOutputAudioStore: MultiOutputAudioStore?
    /// ⌥⇧ + volume keys change the frontmost app's own level.
    var appVolumeKeyHandler: (@MainActor (VolumeKeyCommand) -> Void)?
    let permissionChecker: PermissionChecking
    nonisolated let inputDiagnostics: InputEventDiagnostics
    let brightnessFeatureAccessProvider: @MainActor () -> Bool
    let volumeFeatureAccessProvider: @MainActor () -> Bool
    nonisolated let routingState = MediaKeyRoutingState()
    nonisolated let cursorLocation: @Sendable () -> CGPoint?
    nonisolated let liveDisplaysAtPoint: @Sendable (CGPoint) -> [MediaKeyRoutingSnapshot.LiveDisplayMatch]?
    nonisolated let activeAudioOutputUID: @Sendable () -> String?
    let displayGeometry: @MainActor (UInt32) -> (bounds: CGRect, isActive: Bool)
    var eventTap: InputEventTapWorker?
    var generation: UInt64 = 0
    var routingRefreshTask: Task<Void, Never>?
    var cancellables = Set<AnyCancellable>()

    init(
        dimmingStore: DimmingStore,
        inputSwitchStore: InputSwitchStore,
        hardwareStore: DisplayHardwareStore,
        permissionChecker: PermissionChecking = SystemPermissionChecker(),
        inputDiagnostics: InputEventDiagnostics = LocalHealthMetricsStore.shared.inputEvents,
        brightnessFeatureAccessProvider: @escaping @MainActor () -> Bool = { true },
        volumeFeatureAccessProvider: @escaping @MainActor () -> Bool = { true },
        cursorLocation: @escaping @Sendable () -> CGPoint? = { CGEvent(source: nil)?.location },
        liveDisplaysAtPoint: (@Sendable (CGPoint) -> [MediaKeyRoutingSnapshot.LiveDisplayMatch]?)? = nil,
        activeAudioOutputUID: @escaping @Sendable () -> String? = { SystemVolumeService().defaultOutputDeviceUID() },
        displayGeometry: (@MainActor (UInt32) -> (bounds: CGRect, isActive: Bool))? = nil
    ) {
        self.dimmingStore = dimmingStore
        self.inputSwitchStore = inputSwitchStore
        self.hardwareStore = hardwareStore
        self.permissionChecker = permissionChecker
        self.inputDiagnostics = inputDiagnostics
        self.brightnessFeatureAccessProvider = brightnessFeatureAccessProvider
        self.volumeFeatureAccessProvider = volumeFeatureAccessProvider
        self.cursorLocation = cursorLocation
        self.activeAudioOutputUID = activeAudioOutputUID
        if let displayGeometry {
            self.displayGeometry = displayGeometry
            self.liveDisplaysAtPoint = liveDisplaysAtPoint ?? { _ in nil }
        } else {
            self.displayGeometry = { (CGDisplayBounds($0), CGDisplayIsActive($0) != 0) }
            self.liveDisplaysAtPoint = liveDisplaysAtPoint ?? { CursorDisplayResolver.liveDisplays(at: $0) }
        }
    }

    func start() {
        if eventTap != nil {
            refreshRoutingSnapshot()
            return
        }
        guard hasEventTapPermission() else {
            setMediaKeyError(L10n.string(
                "media.keys.permissionRequired",
                "Erlaube DisplayPilot in Bedienungshilfen und Eingabeüberwachung. Danach Tastenrouting kurz aus- und einschalten."
            ))
            return
        }
        generation &+= 1
        let mask = (CGEventMask(1) << CGEventMask(NSEvent.EventType.systemDefined.rawValue)) |
            (CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue))
        let tap = InputEventTapWorker(eventsOfInterest: mask, diagnostics: inputDiagnostics, kind: .mediaKeys) { [weak self] type, event in
            guard let self else { return Unmanaged.passUnretained(event) }
            return self.handle(type: type, event: event)
        }
        eventTap = tap
        refreshRoutingSnapshot()
        guard tap.start() else {
            routingState.replace(with: nil)
            eventTap = nil
            setMediaKeyError(L10n.string(
                "media.keys.eventTapFailed",
                "DisplayPilot konnte die Standardtasten nicht übernehmen. Bitte Berechtigungen prüfen und Tastenrouting neu aktivieren."
            ))
            return
        }
        observeRoutingChanges()
        setMediaKeyError(nil)
    }

    func stop() {
        generation &+= 1
        routingRefreshTask?.cancel()
        routingRefreshTask = nil
        cancellables.removeAll()
        routingState.replace(with: nil)
        // The routing lock is released before waiting for the worker to stop.
        eventTap?.stop()
        eventTap = nil
        setMediaKeyError(nil)
    }

    nonisolated func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        defer { inputDiagnostics.recordCallback(.mediaKeys, type: type, startedAt: startedAt) }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            return Unmanaged.passUnretained(event) // Recovery belongs to this tap's worker.
        }
        // Ordinary typing never touches a store, reads preferences, or queues UI work.
        if type == .keyDown,
           !Self.isBrightnessFunctionKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) {
            return Unmanaged.passUnretained(event)
        }
        if type != .keyDown,
           AppVolumeStore.keyRoutingActive.isSet,
           event.flags.contains(.maskAlternate), event.flags.contains(.maskShift),
           case .volume(let command)? = Self.mediaKeyPress(type: type, event: event) {
            Task { @MainActor [weak self] in
                guard self?.inputSwitchStore?.isSessionSecuritySuspended == false else { return }
                self?.appVolumeKeyHandler?(command)
            }
            return nil
        }
        // With ⌥, ⌘ or ⌃ these keys are macOS shortcuts (settings panes, fine steps).
        if !event.flags.isDisjoint(with: [.maskAlternate, .maskCommand, .maskControl]) {
            return Unmanaged.passUnretained(event)
        }
        guard let snapshot = routingState.snapshot(),
              let mediaEvent = Self.mediaKeyEvent(type: type, event: event) else {
            return Unmanaged.passUnretained(event)
        }
        let press = mediaEvent.press
        let position = cursorLocation()
        let liveDisplays = position.flatMap(liveDisplaysAtPoint)
        let display = snapshot.display(at: position, liveDisplays: liveDisplays)
        // Read per volume press: switching the output device takes effect immediately.
        let audioOutputUID: String? = if case .volume = press { activeAudioOutputUID() } else { nil }
        // While playing on several devices, keys steer the shared level instead.
        if case .volume(let command) = press, MultiOutputAudioStore.engineActive.isSet {
            if !mediaEvent.isKeyUp {
                Task { @MainActor [weak self] in
                    guard self?.inputSwitchStore?.isSessionSecuritySuspended == false else { return }
                    self?.multiOutputAudioStore?.handleVolumeKey(command)
                }
            }
            return nil
        }
        let intercepted = display?.intercepts(press, activeAudioOutputUID: audioOutputUID) == true
        if mediaEvent.isKeyUp {
            return intercepted ? nil : Unmanaged.passUnretained(event)
        }
        Task { @MainActor [weak self] in
            self?.perform(press, for: display?.id, intercepted: intercepted, generation: snapshot.generation)
        }
        return intercepted ? nil : Unmanaged.passUnretained(event)
    }

    private func hasEventTapPermission() -> Bool {
        if permissionChecker.isAccessibilityTrusted(prompt: false) ||
            permissionChecker.isInputMonitoringTrusted(prompt: false) { return true }
        return permissionChecker.isAccessibilityTrusted(prompt: true) ||
            permissionChecker.isInputMonitoringTrusted(prompt: true)
    }

    private func setMediaKeyError(_ message: String?) {
        dimmingStore?.setFocusedBrightnessError(message)
        inputSwitchStore?.setFocusedVolumeError(message)
    }
}
