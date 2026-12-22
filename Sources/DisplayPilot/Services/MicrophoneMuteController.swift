import Foundation

/// Mutes the default input and keeps it muted while the default changes.
/// Only changes DisplayPilot made itself are ever undone.
@MainActor
final class MicrophoneMuteController {
    static let defaultsKey = "displayPilot.microphone.muteRecords.v1"
    private static let silence: Float = 0.001

    private let hardware: any MicrophoneHardware
    private let feedback: any QuickActionFeedbackPresenting
    private let defaults: UserDefaults
    private(set) var isMuted = false
    private var mutedUID: String?
    /// A process that never touched a microphone leaves the records alone.
    private var ownsRecords = false

    init(
        hardware: any MicrophoneHardware,
        feedback: any QuickActionFeedbackPresenting,
        defaults: UserDefaults = .standard
    ) {
        self.hardware = hardware
        self.feedback = feedback
        self.defaults = defaults
    }

    private(set) var records: [MicrophoneMuteRecord] {
        get {
            defaults.data(forKey: Self.defaultsKey)
                .flatMap { try? JSONDecoder().decode([MicrophoneMuteRecord].self, from: $0) } ?? []
        }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Self.defaultsKey)
            } else {
                defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.defaultsKey)
            }
        }
    }

    @discardableResult
    func toggle() -> Bool {
        ownsRecords = true
        let current = hardware.defaultInputUID()
        if isMuted, current.map(isSilent) ?? true {
            return unmute()
        }
        guard let current else {
            return report(L10n.string("microphone.none", "Es ist kein Mikrofon angeschlossen."), failed: true)
        }
        guard mute(current) else {
            giveUp()
            return report(notMutedMessage(current), failed: true)
        }
        isMuted = true
        mutedUID = current
        restoreRecords(except: current)
        updateObservation()
        return report(L10n.format("microphone.muted", "%@ ist stumm.", name(current)), failed: false)
    }

    /// Runs on every CoreAudio change while something is muted or left to restore.
    func reconcile() {
        guard isMuted else {
            restoreRecords(except: nil)
            return updateObservation()
        }
        let current = hardware.defaultInputUID()
        if let current, !isSilent(current) {
            if current == mutedUID, records.first(where: { $0.uid == current })?.previousVolumes == nil {
                // Someone used the device's own switch on purpose. A raised level
                // is different: meeting apps adjust it on their own.
                _ = unmute()
                return
            }
            guard mute(current) else {
                giveUp()
                report(notMutedMessage(current), failed: true)
                return
            }
        }
        mutedUID = current
        restoreRecords(except: current)
        updateObservation()
    }

    /// Next launch after a crash: nobody sees "muted" anymore, so undo it.
    func recoverAfterCrash() {
        guard !isMuted, !records.isEmpty else { return }
        ownsRecords = true
        reconcile()
    }

    /// Quit: unmute what we muted. Disconnected devices stay recorded.
    func restoreForTermination() {
        guard ownsRecords else { return }
        isMuted = false
        mutedUID = nil
        restoreRecords(except: nil)
        hardware.stopObserving()
    }

    private func unmute() -> Bool {
        isMuted = false
        mutedUID = nil
        restoreRecords(except: nil)
        updateObservation()
        guard let current = hardware.defaultInputUID(), isSilent(current) else {
            return report(L10n.string("microphone.unmuted", "Das Mikrofon ist wieder an."), failed: false)
        }
        if records.contains(where: { $0.uid == current }) {
            isMuted = true
            mutedUID = current
            return report(L10n.format("microphone.unmuteFailed", "%@ ließ sich nicht wieder einschalten.", name(current)), failed: true)
        }
        return report(L10n.format(
            "microphone.mutedElsewhere",
            "%@ bleibt stumm, weil es außerhalb von DisplayPilot stummgeschaltet wurde.",
            name(current)
        ), failed: true)
    }

    private func giveUp() {
        isMuted = false
        mutedUID = nil
        restoreRecords(except: nil)
        updateObservation()
    }

    /// True only when reading the device back shows that nothing gets through.
    private func isSilent(_ uid: String) -> Bool {
        if hardware.muteState(uid: uid) == true { return true }
        let volumes = hardware.inputVolumes(uid: uid)
        return !volumes.isEmpty && volumes.values.allSatisfy { $0 <= Self.silence }
    }

    private func mute(_ uid: String) -> Bool {
        if isSilent(uid) { return true }
        let existing = records.first { $0.uid == uid }
        if hardware.canSetMute(uid: uid) {
            store(existing ?? MicrophoneMuteRecord(uid: uid, previousVolumes: nil))
            if hardware.setMute(true, uid: uid), hardware.muteState(uid: uid) == true { return true }
            if existing == nil { remove(uid) }
        }
        let volumes = hardware.inputVolumes(uid: uid)
        guard !volumes.isEmpty else { return false }
        // Keep the volumes from before the first mute, not an already lowered value.
        store(MicrophoneMuteRecord(uid: uid, previousVolumes: existing?.previousVolumes ?? volumes))
        for element in volumes.keys.sorted() {
            _ = hardware.setInputVolume(0, element: element, uid: uid)
        }
        if isSilent(uid) { return true }
        restore(uid)
        return false
    }

    private func restoreRecords(except keptUID: String?) {
        for record in records where record.uid != keptUID {
            restore(record.uid)
        }
    }

    private func restore(_ uid: String) {
        guard let record = records.first(where: { $0.uid == uid }), hardware.isConnected(uid: uid) else { return }
        if let previous = record.previousVolumes {
            let current = hardware.inputVolumes(uid: uid)
            var failed = current.isEmpty
            for (element, volume) in previous.sorted(by: { $0.key < $1.key }) {
                // A level raised by someone else in the meantime stays.
                guard let value = current[element], value <= Self.silence else { continue }
                if !hardware.setInputVolume(volume, element: element, uid: uid) { failed = true }
            }
            if failed { return }
        } else if hardware.muteState(uid: uid) != false {
            guard hardware.setMute(false, uid: uid), hardware.muteState(uid: uid) == false else { return }
        }
        remove(uid)
    }

    private func store(_ record: MicrophoneMuteRecord) {
        records = records.filter { $0.uid != record.uid } + [record]
    }

    private func remove(_ uid: String) {
        records = records.filter { $0.uid != uid }
    }

    private func updateObservation() {
        guard isMuted || !records.isEmpty else { return hardware.stopObserving() }
        hardware.observe(uid: hardware.defaultInputUID()) { [weak self] in self?.reconcile() }
    }

    private func name(_ uid: String) -> String {
        hardware.deviceName(uid: uid) ?? L10n.string("microphone.title", "Mikrofon")
    }

    private func notMutedMessage(_ uid: String) -> String {
        L10n.format(
            "microphone.muteFailed",
            "%@ ließ sich nicht stummschalten. Man kann dich weiterhin hören.",
            name(uid)
        )
    }

    @discardableResult
    private func report(_ message: String, failed: Bool) -> Bool {
        feedback.show(title: L10n.string("microphone.title", "Mikrofon"), message: message, isFailure: failed)
        return !failed
    }
}
