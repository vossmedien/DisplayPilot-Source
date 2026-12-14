import Combine
import Foundation

@MainActor
final class DiagnosticsEventStore: ObservableObject {
    static let shared = DiagnosticsEventStore()

    @Published private(set) var events: [DiagnosticsEvent] = []

    // Separate from the exportable diagnostics. Never keep window titles, app
    // names, command output or clipboard contents in the local activity view.
    struct Activity: Identifiable {
        enum Kind {
            case snap(WindowSnapAction), snapFailed, interrupted, shake, titleClick, merge(Bool)
            case resumed, fullscreen, gaming, exception
            case display(failed: Bool), automation(id: String, failed: Bool, dryRun: Bool)
        }
        let id = UUID()
        let date = Date()
        let kind: Kind
    }

    @Published private(set) var activities: [Activity] = []

    func recordActivity(_ kind: Activity.Kind) {
        activities = [Activity(kind: kind)] + activities.prefix(39)
    }

    func recordRule(id: String, failed: Bool, dryRun: Bool = false) {
        recordActivity(.automation(id: id, failed: failed, dryRun: dryRun))
    }

    func clearActivities() {
        activities.removeAll()
    }

    private let maximumEventCount: Int

    init(maximumEventCount: Int = 100) {
        self.maximumEventCount = max(1, maximumEventCount)
    }

    func record(
        source: String,
        level: String,
        message: String?,
        settings: DisplayPilotSettings? = nil,
        date: Date = Date()
    ) {
        guard let message else {
            return
        }

        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMessage.isEmpty else {
            return
        }

        if source == "DisplayControl" { recordActivity(.display(failed: level == "error")) }
        let redactionSettings = settings ?? DisplayPilotSettingsStore.shared.settings
        let redactedMessage = PrivacyRedactor.redactSensitiveText(
            trimmedMessage,
            host: redactionSettings.input.lgHost,
            clientKey: redactionSettings.input.lgClientKey,
            macAddress: redactionSettings.input.lgMACAddress
        )

        events.append(DiagnosticsEvent(
            source: source,
            level: level,
            message: redactedMessage,
            occurredAt: Self.timestamp(for: date)
        ))

        if events.count > maximumEventCount {
            events.removeFirst(events.count - maximumEventCount)
        }
    }

    func recordInfo(source: String, message: String?, settings: DisplayPilotSettings? = nil) {
        record(source: source, level: "info", message: message, settings: settings)
    }

    func recordError(source: String, message: String?, settings: DisplayPilotSettings? = nil) {
        record(source: source, level: "error", message: message, settings: settings)
    }

    func clear() {
        events = []
        clearActivities()
    }

    private static func timestamp(for date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }
}
