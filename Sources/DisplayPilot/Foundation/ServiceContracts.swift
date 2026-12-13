import ApplicationServices
import CoreGraphics
import Foundation

protocol DisplayScalingControlling: Sendable {
    func options(for display: DimmableDisplay) throws -> [DisplayScaleOption]
    func apply(_ option: DisplayScaleOption, to display: DimmableDisplay) throws
}

@MainActor
protocol ScreenDimmingControlling: AnyObject {
    func currentDisplays() -> [DimmableDisplay]
    func applyVisualBrightness(_ brightness: Double, to displayID: UInt32)
    func removeMissingDisplayOverlays(activeDisplayIDs: Set<UInt32>)
}

protocol LGDiscovering: Sendable {
    func discover() async throws -> LGDiscoveryResult
}

protocol WebOSInputSwitching: Sendable {
    func switchInput(host: String, usesSecureWebSocket: Bool, clientKey: String?, inputID: String) async throws -> InputSwitchResult
    func requestPairing(host: String, usesSecureWebSocket: Bool, clientKey: String?) async throws -> InputSwitchResult
    func currentInput(host: String, usesSecureWebSocket: Bool, clientKey: String?) async throws -> CurrentInputResult
    func currentVolume(host: String, usesSecureWebSocket: Bool, clientKey: String?) async throws -> WebOSVolumeResult
    func setVolume(host: String, usesSecureWebSocket: Bool, clientKey: String?, normalizedVolume: Double) async throws -> InputSwitchResult
    func setMuted(host: String, usesSecureWebSocket: Bool, clientKey: String?, isMuted: Bool) async throws -> InputSwitchResult
    func turnOff(host: String, usesSecureWebSocket: Bool, clientKey: String?) async throws -> DisplayPowerResult
}

protocol WebOSTrustManaging: Sendable {
    func trustState(for host: String) -> WebOSTrustBindingState
    func resetTrust(for host: String) throws
}

protocol DDCControlling: Sendable {
    func switchInput(display: DisplayIdentity, source: DisplayInputSource) async throws -> InputSwitchResult
    func setPower(display: DisplayIdentity, isOn: Bool, strategy: DDCPhysicalPowerStrategy) async throws -> DisplayPowerResult
    func currentInput(display: DisplayIdentity) async throws -> UInt16
    func readVCPFeature(displayID: CGDirectDisplayID, displayName: String, feature: DDCVCPFeature) async throws -> DDCFeatureValue
    func setVCPFeature(displayID: CGDirectDisplayID, displayName: String, feature: DDCVCPFeature, value: UInt16) async throws -> DDCFeatureValue
    func probeControls(displays: [DimmableDisplay], features: [DDCVCPFeature]) async -> [String: [DDCControlState]]
    func setPower(displayID: CGDirectDisplayID, displayName: String, isOn: Bool, strategy: DDCPhysicalPowerStrategy) async throws -> DisplayPowerResult
    func probe(displays: [DimmableDisplay]) async -> [DDCBridgeDiagnostic]
    func probe(displays: [DisplayIdentity]) async -> [DDCBridgeDiagnostic]
}

protocol NativeDisplayBrightnessControlling: Sendable {
    func brightness(for display: DimmableDisplay) async throws -> Double
    func setBrightness(_ brightness: Double, for display: DimmableDisplay) async throws
}

protocol WakeOnLANSending: Sendable {
    func wake(macAddress: String, host: String?) throws -> DisplayPowerResult
    func arpMACAddress(for host: String) -> String?
}

@MainActor
protocol AlwaysAwakeManaging: AnyObject {
    var isActive: Bool { get }
    var runtimeFailureHandler: ((Error) -> Void)? { get set }
    func enable(settings: AlwaysAwakeSettings) throws
    func disable()
}

protocol ClosedDisplayReadinessChecking: Sendable {
    func currentReadiness() async -> ClosedDisplayReadiness
}

@MainActor
protocol WindowManaging: AnyObject {
    var restorableWindowCount: Int { get }
    var canUndoFocusedWindowChange: Bool { get }
    func hasAccessibilityPermission(prompt: Bool) -> Bool
    func recoverWindows() throws -> WindowRecoveryResult
    func recoverWindows(targetDisplayID: UInt32?) throws -> WindowRecoveryResult
    func restoreWindows() throws -> WindowRestoreResult
    func captureLayout(named name: String) throws -> WindowLayoutSnapshot
    func restoreLayout(_ snapshot: WindowLayoutSnapshot) throws -> WindowLayoutRestoreResult
    func restoreLayout(
        _ snapshot: WindowLayoutSnapshot,
        onlyItemIDs: Set<String>?
    ) throws -> WindowLayoutRestoreResult
    func snapFocusedWindow(_ action: WindowSnapAction) throws -> WindowSnapResult
    func moveFocusedWindow(toDisplayID displayID: String) throws -> WindowMoveResult
    func focusedWindowSpaceTargets() -> [WindowSpaceTransferItem]
    func moveFocusedWindow(toSpace reference: WindowSpaceReference) throws -> WindowSpaceMoveResult
    func constrainFocusedWindow(toVisibleFrame visibleFrame: CGRect) throws -> Bool
    func undoLastFocusedWindowChange() throws -> WindowUndoResult
    func captureFocusedWindowSnapPreset(named name: String) throws -> WindowSnapPreset?
    func applyFocusedWindowSnapPreset(_ preset: WindowSnapPreset) throws -> WindowSnapPresetResult
    func prepareFocusedApplication(processIdentifier: Int32?)
    func focusedWindowFrame() -> CGRect?
}

@MainActor
protocol WindowSpaceControlling: AnyObject {
    var isAvailable: Bool { get }
    func availableSpaces() -> [WindowSpaceReference]
    func windowID(for window: AXUIElement) -> CGWindowID?
    func spaceReference(for windowID: CGWindowID) -> WindowSpaceReference?
    func restore(windowID: CGWindowID, to reference: WindowSpaceReference) -> WindowSpaceRestoreOutcome
}

extension WindowManaging {
    var canUndoFocusedWindowChange: Bool { false }

    func recoverWindows(targetDisplayID: UInt32?) throws -> WindowRecoveryResult {
        try recoverWindows()
    }

    func undoLastFocusedWindowChange() throws -> WindowUndoResult {
        WindowUndoResult(didRestore: false, missingWindow: false)
    }

    func restoreLayout(
        _ snapshot: WindowLayoutSnapshot,
        onlyItemIDs: Set<String>?
    ) throws -> WindowLayoutRestoreResult {
        try restoreLayout(snapshot)
    }

    func constrainFocusedWindow(toVisibleFrame visibleFrame: CGRect) throws -> Bool {
        false
    }

    func captureFocusedWindowSnapPreset(named name: String) throws -> WindowSnapPreset? {
        nil
    }

    func applyFocusedWindowSnapPreset(_ preset: WindowSnapPreset) throws -> WindowSnapPresetResult {
        WindowSnapPresetResult(preset: preset, didApply: false)
    }

    func focusedWindowSpaceTargets() -> [WindowSpaceTransferItem] { [] }

    func moveFocusedWindow(toSpace reference: WindowSpaceReference) throws -> WindowSpaceMoveResult {
        WindowSpaceMoveResult(reference: reference, outcome: .unsupported)
    }

    func prepareFocusedApplication(processIdentifier: Int32?) {}

    func focusedWindowFrame() -> CGRect? { nil }
}

@MainActor
protocol AutomationManaging: AnyObject {
    var rules: [AutomationRule] { get }
    func handle(_ event: AutomationEvent, context: AutomationContext, now: Date)
}

protocol HotKeyManaging: AnyObject {
    func register() throws
    func unregister()
}

protocol PermissionChecking: Sendable {
    func isAccessibilityTrusted(prompt: Bool) -> Bool
    func isInputMonitoringTrusted(prompt: Bool) -> Bool
    func isScreenRecordingTrusted(prompt: Bool) -> Bool
}

protocol MenuBarItemDiscovering: AnyObject, Sendable {
    func discoverItems() async throws -> [MenuBarItemDescriptor]
}

@MainActor
protocol MenuBarItemActivating: AnyObject {
    func activateItem(id: String) throws
}

protocol MenuBarItemMoving: Sendable {
    func moveItem(from source: CGPoint, to target: CGPoint) async throws
}

struct SystemPermissionChecker: PermissionChecking {
    func isAccessibilityTrusted(prompt: Bool) -> Bool {
        guard prompt else {
            return AXIsProcessTrusted()
        }

        let options = [
            "AXTrustedCheckOptionPrompt": true
        ] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func isInputMonitoringTrusted(prompt: Bool) -> Bool {
        if CGPreflightListenEventAccess() {
            return true
        }

        guard prompt else {
            return false
        }

        return CGRequestListenEventAccess()
    }

    func isScreenRecordingTrusted(prompt: Bool) -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }

        guard prompt else {
            return false
        }

        return CGRequestScreenCaptureAccess()
    }
}

extension ScreenDimmingService: ScreenDimmingControlling {}
extension WindowRecoveryService: WindowManaging {}
extension HotKeyService: HotKeyManaging {}
