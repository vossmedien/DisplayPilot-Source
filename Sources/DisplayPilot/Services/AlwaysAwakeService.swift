import Foundation
import IOKit.pwr_mgt

enum PowerAssertionResponse: Equatable {
    case success(IOPMAssertionID)
    case failure(IOReturn)
}

protocol PowerAssertionControlling: AnyObject {
    func createAssertion(type: CFString, reason: CFString) -> PowerAssertionResponse
    func declareUserActivity(reason: CFString) -> PowerAssertionResponse
    func releaseAssertion(_ assertionID: IOPMAssertionID)
}

final class IOKitPowerAssertionController: PowerAssertionControlling {
    func createAssertion(type: CFString, reason: CFString) -> PowerAssertionResponse {
        var assertionID = IOPMAssertionID(0)
        let status = IOPMAssertionCreateWithName(
            type,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &assertionID
        )

        guard status == kIOReturnSuccess else {
            return .failure(status)
        }

        return .success(assertionID)
    }

    func declareUserActivity(reason: CFString) -> PowerAssertionResponse {
        var assertionID = IOPMAssertionID(0)
        let status = IOPMAssertionDeclareUserActivity(
            reason,
            kIOPMUserActiveLocal,
            &assertionID
        )

        guard status == kIOReturnSuccess else {
            return .failure(status)
        }

        return .success(assertionID)
    }

    func releaseAssertion(_ assertionID: IOPMAssertionID) {
        IOPMAssertionRelease(assertionID)
    }
}

enum AlwaysAwakeError: LocalizedError {
    case assertionFailed(kind: String, status: IOReturn)
    case noPreventionEnabled
    case closedLidRequiresHelper

    var errorDescription: String? {
        switch self {
        case .assertionFailed(let kind, let status):
            L10n.format(
                "alwaysAwake.error.assertionFailed",
                "Always Awake konnte %@ nicht aktivieren. IOKit-Status: %d.",
                kind,
                status
            )
        case .noPreventionEnabled:
            L10n.string(
                "alwaysAwake.error.noPreventionEnabled",
                "Aktiviere mindestens eine Wachhalten-Option."
            )
        case .closedLidRequiresHelper:
            L10n.string("alwaysAwake.power.helperRequired", "Der Zuklappmodus benötigt den freigegebenen Energie-Helfer.")
        }
    }
}

@MainActor
final class AlwaysAwakeService: AlwaysAwakeManaging {
    var runtimeFailureHandler: ((Error) -> Void)?
    private var displayAssertionID: IOPMAssertionID?
    private var systemAssertionID: IOPMAssertionID?
    private var userActivityAssertionID: IOPMAssertionID?
    private var userActivityTimer: Timer?
    private let powerAssertions: PowerAssertionControlling
    private let userActivityInterval: TimeInterval

    init(
        powerAssertions: PowerAssertionControlling = IOKitPowerAssertionController(),
        userActivityInterval: TimeInterval = 30
    ) {
        self.powerAssertions = powerAssertions
        self.userActivityInterval = userActivityInterval
    }

    var isActive: Bool {
        displayAssertionID != nil || systemAssertionID != nil || userActivityAssertionID != nil
    }

    func enable(settings: AlwaysAwakeSettings) throws {
        disable()

        // PreventSystemSleep is explicitly unsupported by Apple's IOPMLib contract.
        // Closed-lid work is a separately authorized, leased helper operation.
        guard !settings.closedDisplayModeEnabled else { throw AlwaysAwakeError.closedLidRequiresHelper }

        guard settings.hasEnabledPrevention || settings.closedDisplayModeEnabled else {
            throw AlwaysAwakeError.noPreventionEnabled
        }

        do {
            if settings.preventsDisplaySleep {
                displayAssertionID = try createAssertion(
                    type: kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                    kind: L10n.string("alwaysAwake.assertion.display", "Display-Ruhezustand")
                )
            }

            if settings.preventsSystemSleep {
                systemAssertionID = try createAssertion(
                    type: kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                    kind: L10n.string("alwaysAwake.assertion.system", "System-Ruhezustand")
                )
            }

            if settings.preventsScreenSaver {
                try startUserActivityPinger()
            }
            DisplayPilotLog.app.info("Always Awake enabled")
        } catch {
            disable()
            throw error
        }
    }

    func disable() {
        if let displayAssertionID {
            powerAssertions.releaseAssertion(displayAssertionID)
            self.displayAssertionID = nil
        }

        if let systemAssertionID {
            powerAssertions.releaseAssertion(systemAssertionID)
            self.systemAssertionID = nil
        }

        userActivityTimer?.invalidate()
        userActivityTimer = nil
        releaseUserActivityAssertion()
        DisplayPilotLog.app.info("Always Awake disabled")
    }

    private func createAssertion(type: CFString, kind: String) throws -> IOPMAssertionID {
        let reason = L10n.string(
            "alwaysAwake.reason",
            "DisplayPilot Always Awake ist aktiviert."
        ) as CFString

        switch powerAssertions.createAssertion(type: type, reason: reason) {
        case .success(let assertionID):
            return assertionID
        case .failure(let status):
            throw AlwaysAwakeError.assertionFailed(kind: kind, status: status)
        }
    }

    private func startUserActivityPinger() throws {
        try declareUserActivity()

        let timer = Timer(timeInterval: userActivityInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshUserActivity()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        userActivityTimer = timer
    }

    /// A queued timer callback must not reacquire resources after disable.
    func refreshUserActivity() {
        guard userActivityTimer != nil else { return }
        do {
            try declareUserActivity()
        } catch {
            disable()
            runtimeFailureHandler?(error)
        }
    }

    private func declareUserActivity() throws {
        releaseUserActivityAssertion()

        let reason = L10n.string(
            "alwaysAwake.reason",
            "DisplayPilot Always Awake ist aktiviert."
        ) as CFString

        switch powerAssertions.declareUserActivity(reason: reason) {
        case .success(let assertionID):
            userActivityAssertionID = assertionID
        case .failure(let status):
            throw AlwaysAwakeError.assertionFailed(
                kind: L10n.string("alwaysAwake.assertion.screenSaver", "Bildschirmschoner"),
                status: status
            )
        }
    }

    private func releaseUserActivityAssertion() {
        if let userActivityAssertionID {
            powerAssertions.releaseAssertion(userActivityAssertionID)
            self.userActivityAssertionID = nil
        }
    }
}
