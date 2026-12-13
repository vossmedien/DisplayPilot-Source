import Combine
import Foundation

@MainActor
final class DiagnosticsEventStore: ObservableObject {
    static let shared = DiagnosticsEventStore()

    @Published private(set) var events: [DiagnosticsEvent] = []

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
    }

    private static func timestamp(for date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }
}
