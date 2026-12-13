import Foundation

struct AdaptiveDisplayCalibration: Codable, Equatable, Identifiable, Sendable {
    var displayKey: String
    var minimumBrightness: Double
    var maximumBrightness: Double
    var gain: Double
    var offset: Double
    var learnedCorrection: Double

    var id: String { displayKey }

    init(
        displayKey: String,
        minimumBrightness: Double = 0.1,
        maximumBrightness: Double = 1,
        gain: Double = 1,
        offset: Double = 0,
        learnedCorrection: Double = 0
    ) {
        self.displayKey = displayKey
        self.minimumBrightness = minimumBrightness
        self.maximumBrightness = maximumBrightness
        self.gain = gain
        self.offset = offset
        self.learnedCorrection = learnedCorrection
    }

    func normalized() -> Self {
        var value = self
        value.displayKey = String(displayKey.trimmingCharacters(in: .whitespacesAndNewlines).prefix(255))
        value.minimumBrightness = min(max(minimumBrightness, 0), 1)
        value.maximumBrightness = min(max(maximumBrightness, value.minimumBrightness), 1)
        value.gain = min(max(gain, 0.25), 2)
        value.offset = min(max(offset, -0.5), 0.5)
        value.learnedCorrection = min(max(learnedCorrection, -0.3), 0.3)
        return value
    }
}

struct AdaptiveDisplaySchedule: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var weekdays: Set<Int>
    var startMinute: Int
    var endMinute: Int
    var targetBrightness: Double
    var isEnabled: Bool

    init(
        id: String = UUID().uuidString,
        name: String = "",
        weekdays: Set<Int> = Set(1...7),
        startMinute: Int = 8 * 60,
        endMinute: Int = 18 * 60,
        targetBrightness: Double = 0.7,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.weekdays = weekdays
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.targetBrightness = targetBrightness
        self.isEnabled = isEnabled
    }

    func normalized() -> Self {
        var value = self
        value.id = id.isEmpty ? UUID().uuidString : id
        value.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        value.weekdays = Set(weekdays.filter { (1...7).contains($0) })
        value.startMinute = min(max(startMinute, 0), 1_439)
        value.endMinute = min(max(endMinute, 0), 1_439)
        value.targetBrightness = min(max(targetBrightness, 0), 1)
        return value
    }
}

struct AdaptiveDisplaySettings: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var isPaused: Bool
    var syncsExternalDisplays: Bool
    var usesAmbientLight: Bool
    var usesSchedules: Bool
    var usesSolarAnchors: Bool
    var sunriseMinute: Int
    var sunsetMinute: Int
    var solarDayBrightness: Double
    var solarNightBrightness: Double
    var hysteresis: Double
    var transitionDuration: TimeInterval
    var manualOverrideUntil: Date?
    var calibrationsByDisplayKey: [String: AdaptiveDisplayCalibration]
    var schedules: [AdaptiveDisplaySchedule]
    var brightnessByBundleIdentifier: [String: Double]
    var brightnessByWorkspaceID: [String: Double]

    init(
        isEnabled: Bool = false,
        isPaused: Bool = false,
        syncsExternalDisplays: Bool = true,
        usesAmbientLight: Bool = false,
        usesSchedules: Bool = false,
        usesSolarAnchors: Bool = false,
        sunriseMinute: Int = 7 * 60,
        sunsetMinute: Int = 20 * 60,
        solarDayBrightness: Double = 0.75,
        solarNightBrightness: Double = 0.35,
        hysteresis: Double = 0.025,
        transitionDuration: TimeInterval = 1.2,
        manualOverrideUntil: Date? = nil,
        calibrationsByDisplayKey: [String: AdaptiveDisplayCalibration] = [:],
        schedules: [AdaptiveDisplaySchedule] = [],
        brightnessByBundleIdentifier: [String: Double] = [:],
        brightnessByWorkspaceID: [String: Double] = [:]
    ) {
        self.isEnabled = isEnabled
        self.isPaused = isPaused
        self.syncsExternalDisplays = syncsExternalDisplays
        self.usesAmbientLight = usesAmbientLight
        self.usesSchedules = usesSchedules
        self.usesSolarAnchors = usesSolarAnchors
        self.sunriseMinute = sunriseMinute
        self.sunsetMinute = sunsetMinute
        self.solarDayBrightness = solarDayBrightness
        self.solarNightBrightness = solarNightBrightness
        self.hysteresis = hysteresis
        self.transitionDuration = transitionDuration
        self.manualOverrideUntil = manualOverrideUntil
        self.calibrationsByDisplayKey = calibrationsByDisplayKey
        self.schedules = schedules
        self.brightnessByBundleIdentifier = brightnessByBundleIdentifier
        self.brightnessByWorkspaceID = brightnessByWorkspaceID
    }

    func normalized() -> Self {
        var value = self
        value.sunriseMinute = min(max(sunriseMinute, 0), 1_439)
        value.sunsetMinute = min(max(sunsetMinute, 0), 1_439)
        value.solarDayBrightness = min(max(solarDayBrightness, 0), 1)
        value.solarNightBrightness = min(max(solarNightBrightness, 0), 1)
        value.hysteresis = min(max(hysteresis, 0.005), 0.2)
        value.transitionDuration = min(max(transitionDuration, 0), 10)
        value.calibrationsByDisplayKey = Dictionary(uniqueKeysWithValues: calibrationsByDisplayKey.values
            .map { $0.normalized() }.filter { !$0.displayKey.isEmpty }.map { ($0.displayKey, $0) })
        value.schedules = schedules.map { $0.normalized() }
        value.brightnessByBundleIdentifier = Self.normalizedTargets(brightnessByBundleIdentifier)
        value.brightnessByWorkspaceID = Self.normalizedTargets(brightnessByWorkspaceID)
        return value
    }

    private static func normalizedTargets(_ values: [String: Double]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: values.compactMap { key, brightness in
            let cleaned = String(key.trimmingCharacters(in: .whitespacesAndNewlines).prefix(255))
            return cleaned.isEmpty ? nil : (cleaned, min(max(brightness, 0), 1))
        })
    }
}

enum AdaptiveDisplayReason: String, Codable, Equatable, Sendable {
    case synchronizedBrightness
    case ambientLight
    case schedule
    case applicationProfile
    case workspaceProfile
    case manualCorrection
    case manualOverride
}

struct AdaptiveDisplayDecision: Equatable, Identifiable, Sendable {
    var displayKey: String
    var displayName: String
    var targetBrightness: Double
    var reason: AdaptiveDisplayReason
    var sourceDescription: String

    var id: String { displayKey }
}

struct AmbientLightReading: Equatable, Sendable {
    var lux: Double
    var source: String
    var measuredAt: Date
}

enum AmbientLightAvailability: Equatable, Sendable {
    case available(AmbientLightReading)
    case unavailable(String)
}
