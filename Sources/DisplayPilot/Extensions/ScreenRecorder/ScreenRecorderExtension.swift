import Foundation

actor ScreenRecorderExtension: DisplayPilotExtension {
    nonisolated let descriptor: DisplayPilotExtensionDescriptor
    private let workspaceController: ScreenRecorderWorkspaceController
    private var isStarted = false

    init(
        descriptor: DisplayPilotExtensionDescriptor,
        workspaceController: ScreenRecorderWorkspaceController
    ) {
        self.descriptor = descriptor
        self.workspaceController = workspaceController
    }

    func start(context _: DisplayPilotExtensionContext) async throws {
        // Keep the workspace available when Screen Recording is missing or was
        // revoked. Source picking/capture enforces that permission at the
        // operation boundary, while existing projects must remain readable and
        // exportable.
        isStarted = true
        await workspaceController.prepare()
    }

    func stop() async {
        isStarted = false
        await workspaceController.extensionWasDisabled()
    }

    func execute(
        _ command: DisplayPilotExtensionCommand,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult {
        guard isStarted else { throw DisplayPilotExtensionError.inactive(descriptor.id) }
        switch command.commandID {
        case .openRecorder:
            await workspaceController.showDefaultWorkspace()
        case .newRecording:
            await workspaceController.beginNewRecording()
        case .pauseOrResumeRecording:
            await workspaceController.pauseOrResumeRecording()
        case .stopRecording:
            try await workspaceController.stopRecording()
        default:
            throw DisplayPilotExtensionError.unsupportedCommand(command.commandID)
        }
        return .completed
    }
}
