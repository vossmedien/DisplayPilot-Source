import DisplayPilotPowerIPC

protocol PowerHelperMessaging: Sendable {
    func send(_ request: PowerHelperRequest) async throws -> PowerHelperSnapshot
    func disconnect() async
}

protocol PowerHelperRegistering: Sendable {
    func availability() async -> PowerHelperAvailability
    func register() async throws -> PowerHelperAvailability
    func unregister(afterStopping client: any PowerHelperMessaging) async throws -> PowerHelperAvailability
}
