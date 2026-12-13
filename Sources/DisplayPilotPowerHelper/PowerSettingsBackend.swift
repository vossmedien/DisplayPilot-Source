import DisplayPilotPowerIPC
import Foundation
import IOKit

enum PowerSetting: String, Codable, CaseIterable {
    case sleepDisabled, batteryLowPower, adapterLowPower, batteryPowerMode, adapterPowerMode

    var arguments: [String] {
        switch self {
        case .sleepDisabled: ["-a", "disablesleep"]
        case .batteryLowPower: ["-b", "lowpowermode"]
        case .adapterLowPower: ["-c", "lowpowermode"]
        case .batteryPowerMode: ["-b", "powermode"]
        case .adapterPowerMode: ["-c", "powermode"]
        }
    }

    func accepts(_ value: Int) -> Bool {
        switch self {
        case .batteryPowerMode, .adapterPowerMode: (0...2).contains(value)
        default: (0...1).contains(value)
        }
    }
}

struct PowerSettingChange: Codable {
    let setting: PowerSetting
    let previous: Int
    let applied: Int
    var hasWriteIntent = false
    var isFinished = false
}

struct PowerSettingsSnapshot {
    var values: [PowerSetting: Int]

    var lowPowerAvailable: Bool {
        (values[.batteryLowPower] != nil || values[.batteryPowerMode] != nil) &&
            (values[.adapterLowPower] != nil || values[.adapterPowerMode] != nil)
    }

    func changes(lowPower: Bool) throws -> [PowerSettingChange] {
        guard values[.sleepDisabled] == 0 else { throw PowerHelperFailure.alreadyManaged }
        if lowPower && !lowPowerAvailable { throw PowerHelperFailure.unsupported }
        var changes = [PowerSettingChange]()
        if lowPower {
            for setting in PowerSetting.allCases where setting != .sleepDisabled {
                if let value = values[setting], value != 1 {
                    changes.append(.init(setting: setting, previous: value, applied: 1))
                }
            }
        }
        changes.append(.init(setting: .sleepDisabled, previous: 0, applied: 1))
        return changes
    }
}

struct PowerSettingsBackend {
    let runner = PowerCommandRunner()

    func snapshot() throws -> PowerSettingsSnapshot {
        let observedSleepDisabled = try Self.readSleepDisabled()
        let system = try runner.run(["-g"])
        let profiles = try runner.run(["-g", "custom"])
        let snapshot = try Self.parse(system: system, profiles: profiles, observedSleepDisabled: observedSleepDisabled)
        guard try Self.readSleepDisabled() == observedSleepDisabled else { throw PowerHelperFailure.settingsChanged }
        return snapshot
    }

    func set(_ setting: PowerSetting, value: Int) throws {
        guard setting.accepts(value) else { throw PowerHelperFailure.invalidRequest }
        _ = try runner.run(setting.arguments + [String(value)])
    }

    /// pmset can return before the power daemon and root-domain snapshot agree.
    /// Verification remains bounded and never performs another write.
    func waitForValue(_ setting: PowerSetting, expected: Int, timeout: TimeInterval = 2) throws -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        repeat {
            do {
                if try snapshot().values[setting] == expected { return true }
            } catch PowerHelperFailure.settingsChanged {
                // A snapshot spanning propagation cannot prove a foreign change.
            }
            if ProcessInfo.processInfo.systemUptime >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.08)
        } while true
    }

    /// XNU publishes the OSBoolean that it queues as kPowerEventUserDisabledSleep.
    /// A missing/unknown registry property is never interpreted as "sleep enabled".
    private static func readSleepDisabled() throws -> Bool {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard entry != IO_OBJECT_NULL else { throw PowerHelperFailure.unsupported }
        defer { IOObjectRelease(entry) }
        guard let value = IORegistryEntryCreateCFProperty(entry, "SleepDisabled" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
              CFGetTypeID(value) == CFBooleanGetTypeID()
        else { throw PowerHelperFailure.unsupported }
        return CFEqual(value, kCFBooleanTrue)
    }

    static func parse(
        system: String, profiles: String, observedSleepDisabled: Bool? = nil
    ) throws -> PowerSettingsSnapshot {
        var values = [PowerSetting: Int]()
        for line in system.split(whereSeparator: \.isNewline) {
            let tokens = line.split(whereSeparator: \.isWhitespace)
            if tokens.first == "SleepDisabled" {
                guard tokens.count == 2, let value = Int(tokens[1]), (0...1).contains(value),
                      values[.sleepDisabled] == nil else { throw PowerHelperFailure.unsupported }
                values[.sleepDisabled] = value
            }
        }
        // IOPMCopySystemPowerSettings reads custom CFPreferences, not the live kernel flag.
        // pmset omits SleepDisabled when unset; only an explicitly observed CFBoolean fills that gap.
        if let observedSleepDisabled {
            let observed = observedSleepDisabled ? 1 : 0
            if let configured = values[.sleepDisabled], configured != observed {
                throw PowerHelperFailure.settingsChanged
            }
            values[.sleepDisabled] = observed
        }
        guard values[.sleepDisabled] != nil else { throw PowerHelperFailure.unsupported }
        var isBattery: Bool?
        for line in profiles.split(whereSeparator: \.isNewline) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasSuffix(":") {
                isBattery = text == "Battery Power:" ? true : text == "AC Power:" ? false : nil
                continue
            }
            let tokens = text.split(whereSeparator: \.isWhitespace)
            guard let isBattery, tokens.count == 2, let value = Int(tokens[1]) else { continue }
            let setting: PowerSetting
            switch tokens[0] {
            case "lowpowermode": setting = isBattery ? .batteryLowPower : .adapterLowPower
            case "powermode": setting = isBattery ? .batteryPowerMode : .adapterPowerMode
            default: continue
            }
            guard setting.accepts(value), values[setting] == nil else { throw PowerHelperFailure.unsupported }
            values[setting] = value
        }
        guard !(values[.batteryLowPower] != nil && values[.batteryPowerMode] != nil),
              !(values[.adapterLowPower] != nil && values[.adapterPowerMode] != nil)
        else { throw PowerHelperFailure.unsupported }
        return PowerSettingsSnapshot(values: values)
    }
}
