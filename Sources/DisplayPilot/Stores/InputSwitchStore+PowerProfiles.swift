import Foundation

extension InputSwitchStore {
    func waitUntilIdleForQueuedPower() async {
        for _ in 0..<80 {
            if !isWorking {
                return
            }

            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    func powerTargets(
        from statesByDisplayID: [String: DisplayPowerCommandState],
        displays: [DimmableDisplay]
    ) -> [PowerProfileTarget] {
        var targets: [PowerProfileTarget] = []
        var handledIDs = Set<String>()

        for display in displays where !display.isBuiltIn {
            let targetID = powerStateID(for: display)
            guard let state = statesByDisplayID[targetID],
                  state != .unknown
            else {
                continue
            }

            targets.append(PowerProfileTarget(id: targetID, title: display.name, state: state, kind: .display(display)))
            handledIDs.insert(targetID)
        }

        if let lgState = statesByDisplayID[Self.lgPowerStateID],
           lgState != .unknown,
           !handledIDs.contains(Self.lgPowerStateID) {
            targets.append(PowerProfileTarget(
                id: Self.lgPowerStateID,
                title: "LG webOS",
                state: lgState,
                kind: .configuredLG
            ))
        }

        return targets
    }
}

struct PowerProfileTarget: Sendable {
    enum Kind: Sendable {
        case display(DimmableDisplay)
        case configuredLG
    }

    let id: String
    let title: String
    let state: DisplayPowerCommandState
    let kind: Kind
}
