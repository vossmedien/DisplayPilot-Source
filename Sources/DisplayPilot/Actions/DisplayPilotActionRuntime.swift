import Foundation

@MainActor
final class DisplayPilotActionRuntime {
    static let shared = DisplayPilotActionRuntime()

    typealias Executor = @MainActor (DisplayPilotActionRequest) -> DisplayPilotActionResult
    typealias AsyncExecutor = @MainActor (DisplayPilotActionRequest) async -> DisplayPilotActionResult
    typealias EntityProvider = @MainActor () -> [DisplayPilotActionEntitySnapshot]
    typealias AvailabilityProvider = @MainActor (DisplayPilotActionRequest) -> DisplayPilotCommandAvailability

    private var executor: Executor?
    private var asyncExecutor: AsyncExecutor?
    private var entityProvider: EntityProvider?
    private var availabilityProvider: AvailabilityProvider?

    func install(
        executor: @escaping Executor,
        asyncExecutor: AsyncExecutor? = nil,
        entityProvider: @escaping EntityProvider,
        availabilityProvider: AvailabilityProvider? = nil
    ) {
        self.executor = executor
        self.asyncExecutor = asyncExecutor
        self.entityProvider = entityProvider
        self.availabilityProvider = availabilityProvider
    }

    func uninstall() {
        executor = nil
        asyncExecutor = nil
        entityProvider = nil
        availabilityProvider = nil
    }

    func execute(_ request: DisplayPilotActionRequest) -> DisplayPilotActionResult {
        guard let executor else {
            return .failure(L10n.string("actions.runtime.unavailable", "DisplayPilot ist noch nicht bereit."))
        }
        return executor(request)
    }

    func executeAwaitingCompletion(_ request: DisplayPilotActionRequest) async -> DisplayPilotActionResult {
        guard let asyncExecutor else { return execute(request) }
        return await asyncExecutor(request)
    }

    func entities(kind: DisplayPilotActionEntitySnapshot.Kind) -> [DisplayPilotActionEntitySnapshot] {
        entityProvider?().filter { $0.kind == kind } ?? []
    }

    func availability(for request: DisplayPilotActionRequest) -> DisplayPilotCommandAvailability {
        availabilityProvider?(request) ?? .available
    }
}
