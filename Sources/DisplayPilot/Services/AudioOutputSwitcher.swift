import Foundation

struct AudioOutputCandidate: Equatable, Sendable {
    let uid: String
    let name: String
    var hasOutputStreams = true
    var canBeDefault = true
    var isHidden = false
    /// Loopback drivers and combined devices: nothing audible, or not one device.
    var isVirtual = false
    var isAlive = true
}

@MainActor
protocol AudioOutputSwitchingHardware: AnyObject {
    func outputCandidates() -> [AudioOutputCandidate]
    func defaultOutputUID() -> String?
    func setDefaultOutput(uid: String) -> Bool
}

/// Moves the macOS default output to the next usable device.
@MainActor
final class AudioOutputSwitcher {
    /// Aggregate devices DisplayPilot creates for itself.
    static let ownDeviceUIDPrefix = "de.vossmedien.DisplayPilot."

    private let hardware: any AudioOutputSwitchingHardware
    private let feedback: any QuickActionFeedbackPresenting
    private let isPlayingOnSeveralDevices: @MainActor () -> Bool

    init(
        hardware: any AudioOutputSwitchingHardware,
        feedback: any QuickActionFeedbackPresenting,
        isPlayingOnSeveralDevices: @escaping @MainActor () -> Bool
    ) {
        self.hardware = hardware
        self.feedback = feedback
        self.isPlayingOnSeveralDevices = isPlayingOnSeveralDevices
    }

    /// Sorted by name so the order does not depend on when a device appeared.
    static func usable(_ candidates: [AudioOutputCandidate]) -> [AudioOutputCandidate] {
        candidates
            .filter {
                $0.hasOutputStreams && $0.canBeDefault && !$0.isHidden && !$0.isVirtual && $0.isAlive
                    && !$0.uid.hasPrefix(ownDeviceUIDPrefix)
            }
            .sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.uid < $1.uid : order == .orderedAscending
            }
    }

    @discardableResult
    func switchToNext() -> Bool {
        let title = L10n.string("audioSwitch.title", "Tonausgabe")
        guard !isPlayingOnSeveralDevices() else {
            return fail(title, L10n.string(
                "audioSwitch.multiOutputActive",
                "Du hörst gerade auf mehreren Geräten. Beende das zuerst."
            ))
        }
        let devices = Self.usable(hardware.outputCandidates())
        let currentUID = hardware.defaultOutputUID()
        let currentIndex = devices.firstIndex { $0.uid == currentUID }
        guard !devices.isEmpty else {
            return fail(title, L10n.string("audioSwitch.none", "Es ist kein Ausgabegerät angeschlossen."))
        }
        let next = devices[currentIndex.map { ($0 + 1) % devices.count } ?? 0]
        guard next.uid != currentUID else {
            feedback.show(
                title: title,
                message: L10n.format("audioSwitch.onlyOne", "%@ ist das einzige Ausgabegerät.", next.name),
                isFailure: false
            )
            return false
        }
        guard hardware.setDefaultOutput(uid: next.uid) else {
            return fail(title, L10n.format("audioSwitch.failed", "%@ ließ sich nicht auswählen.", next.name))
        }
        feedback.show(title: title, message: next.name, isFailure: false)
        return true
    }

    private func fail(_ title: String, _ message: String) -> Bool {
        feedback.show(title: title, message: message, isFailure: true)
        return false
    }
}
