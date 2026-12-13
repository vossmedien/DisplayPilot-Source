import Foundation

enum AdaptiveDisplayEngine {
    static func mappedBrightness(source: Double, calibration: AdaptiveDisplayCalibration) -> Double {
        let value = source * calibration.gain + calibration.offset + calibration.learnedCorrection
        return min(max(value, calibration.minimumBrightness), calibration.maximumBrightness)
    }

    static func shouldApply(current: Double, target: Double, hysteresis: Double) -> Bool {
        abs(current - target) >= min(max(hysteresis, 0), 1)
    }

    static func learnedCorrection(
        expected: Double,
        manuallySelected: Double,
        currentCorrection: Double,
        learningRate: Double = 0.2
    ) -> Double {
        let rate = min(max(learningRate, 0), 1)
        let next = currentCorrection + (manuallySelected - expected) * rate
        return min(max(next, -0.3), 0.3)
    }

    static func ambientBrightness(lux: Double) -> Double {
        let boundedLux = min(max(lux, 0), 100_000)
        return min(max(0.12 + log10(boundedLux + 1) * 0.2, 0.12), 1)
    }

    static func scheduleTarget(
        at date: Date,
        schedules: [AdaptiveDisplaySchedule],
        calendar: Calendar = .current
    ) -> AdaptiveDisplaySchedule? {
        let weekday = calendar.component(.weekday, from: date)
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return schedules.filter { schedule in
            guard schedule.isEnabled, schedule.weekdays.contains(weekday) else { return false }
            if schedule.startMinute <= schedule.endMinute {
                return (schedule.startMinute...schedule.endMinute).contains(minute)
            }
            return minute >= schedule.startMinute || minute <= schedule.endMinute
        }
        .sorted { $0.id < $1.id }
        .first
    }

    static func solarTarget(at date: Date, settings: AdaptiveDisplaySettings, calendar: Calendar = .current) -> Double {
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let isDay: Bool
        if settings.sunriseMinute <= settings.sunsetMinute {
            isDay = (settings.sunriseMinute...settings.sunsetMinute).contains(minute)
        } else {
            isDay = minute >= settings.sunriseMinute || minute <= settings.sunsetMinute
        }
        return isDay ? settings.solarDayBrightness : settings.solarNightBrightness
    }
}

protocol AmbientLightReadingProviding: Sendable {
    func currentReading() async -> AmbientLightAvailability
}

struct PublicAmbientLightSensorProvider: AmbientLightReadingProviding {
    func currentReading() async -> AmbientLightAvailability {
        .unavailable(L10n.string(
            "adaptive.sensor.publicUnavailable",
            "macOS stellt auf diesem Mac keine stabile öffentliche Umgebungslicht-API für Drittanbieter bereit. Sync und Zeitpläne bleiben verfügbar."
        ))
    }
}
