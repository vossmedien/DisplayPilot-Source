import Foundation

extension AutomationTrigger {
    var normalizedSystemHealthValues: AutomationTrigger {
        switch self {
        case .batteryLevel(let threshold, let direction, let hysteresis):
            .batteryLevel(
                thresholdPercent: threshold.isFinite ? min(max(threshold, 1), 99) : 25,
                direction: direction,
                hysteresisPercent: hysteresis.isFinite ? min(max(hysteresis, 1), 20) : 5
            )
        case .freeStorageBelow(let gigabytes, let hysteresis):
            .freeStorageBelow(
                gigabytes: gigabytes.isFinite ? min(max(gigabytes, 1), 10_000) : 20,
                hysteresisGigabytes: hysteresis.isFinite ? min(max(hysteresis, 1), 100) : 2
            )
        default: self
        }
    }

    var systemHealthDemand: SystemHealthDemand {
        switch self {
        case .powerSource, .batteryLevel:
            .power
        case .thermalState:
            .thermal
        case .memoryPressure:
            .memory
        case .freeStorageBelow:
            .storage
        case .networkAvailability:
            .network
        default:
            []
        }
    }

    func evaluateSystemHealthTransition(
        previous: SystemHealthSnapshot,
        current: SystemHealthSnapshot,
        armed storedArmed: Bool?
    ) -> (matches: Bool, armed: Bool) {
        switch self {
        case .batteryLevel(let threshold, let direction, let hysteresis):
            guard let old = previous.batteryLevelPercent,
                  let new = current.batteryLevelPercent else { return (false, storedArmed ?? false) }
            let normalizedThreshold = min(max(threshold, 1), 99)
            let normalizedHysteresis = min(max(hysteresis, 1), 20)
            let initialArmed = direction == .below
                ? old >= normalizedThreshold + normalizedHysteresis
                : old <= normalizedThreshold - normalizedHysteresis
            var armed = storedArmed ?? initialArmed
            if !armed {
                if direction == .below, new >= normalizedThreshold + normalizedHysteresis { armed = true }
                if direction == .above, new <= normalizedThreshold - normalizedHysteresis { armed = true }
                return (false, armed)
            }
            let crossed = direction == .below
                ? new <= normalizedThreshold
                : new >= normalizedThreshold
            return crossed ? (true, false) : (false, true)

        case .thermalState(let threshold):
            guard let old = previous.thermalState, let new = current.thermalState else {
                return (false, storedArmed ?? false)
            }
            var armed = storedArmed ?? (old < threshold)
            if !armed, new < threshold { armed = true }
            guard armed, new >= threshold else { return (false, armed) }
            return (true, false)

        case .memoryPressure(let threshold):
            guard let old = previous.memoryPressure, let new = current.memoryPressure else {
                return (false, storedArmed ?? false)
            }
            var armed = storedArmed ?? (old < threshold)
            if !armed, new < threshold { armed = true }
            guard armed, new >= threshold else { return (false, armed) }
            return (true, false)

        case .freeStorageBelow(let gigabytes, let hysteresisGigabytes):
            guard let old = previous.freeStorageBytes, let new = current.freeStorageBytes else {
                return (false, storedArmed ?? false)
            }
            let threshold = Int64(min(max(gigabytes, 1), 10_000) * 1_000_000_000)
            let hysteresis = Int64(min(max(hysteresisGigabytes, 1), 100) * 1_000_000_000)
            var armed = storedArmed ?? (old >= threshold + hysteresis)
            if !armed, new >= threshold + hysteresis { armed = true }
            guard armed, new <= threshold else { return (false, armed) }
            return (true, false)

        case .networkAvailability(let isAvailable):
            guard let old = previous.networkAvailable,
                  let new = current.networkAvailable,
                  old != new else { return (false, true) }
            return (new == isAvailable, true)

        default:
            return (false, storedArmed ?? true)
        }
    }
}

extension AutomationCondition {
    var normalizedSystemHealthValues: AutomationCondition {
        switch self {
        case .batteryLevel(let threshold, let direction):
            .batteryLevel(
                thresholdPercent: threshold.isFinite ? min(max(threshold, 1), 99) : 30,
                direction: direction
            )
        case .freeStorageBelow(let gigabytes):
            .freeStorageBelow(gigabytes: gigabytes.isFinite ? min(max(gigabytes, 1), 10_000) : 20)
        default: self
        }
    }

    var systemHealthDemand: SystemHealthDemand {
        switch self {
        case .batteryLevel, .powerSource:
            .power
        case .thermalState:
            .thermal
        case .memoryPressure:
            .memory
        case .freeStorageBelow:
            .storage
        case .networkAvailability, .networkInterface:
            .network
        default:
            []
        }
    }
}

extension AutomationRule {
    static let defaultSystemHealthCooldownMilliseconds = 60_000
    static let minimumSystemHealthCooldownMilliseconds = 5_000

    var systemHealthDemand: SystemHealthDemand {
        conditions.reduce(into: trigger.systemHealthDemand) { demand, condition in
            demand.formUnion(condition.systemHealthDemand)
        }
    }

    mutating func normalizeSystemHealthRuntimePolicy() {
        guard !systemHealthDemand.isEmpty else {
            // Cooldown was introduced specifically for System Health signals.
            // Do not leave a hidden health throttle behind when a rule is
            // changed back to an ordinary event trigger/condition set.
            cooldownMilliseconds = 0
            return
        }
        cooldownMilliseconds = cooldownMilliseconds <= 0
            ? Self.defaultSystemHealthCooldownMilliseconds
            : max(cooldownMilliseconds, Self.minimumSystemHealthCooldownMilliseconds)
    }
}

extension Collection where Element == AutomationRule {
    var enabledSystemHealthDemand: SystemHealthDemand {
        reduce(into: SystemHealthDemand()) { demand, rule in
            guard rule.isEnabled else { return }
            demand.formUnion(rule.systemHealthDemand)
        }
    }
}
