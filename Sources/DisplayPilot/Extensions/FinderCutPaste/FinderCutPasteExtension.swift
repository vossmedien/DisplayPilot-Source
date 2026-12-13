import Foundation

protocol FinderCutPasteStatusProviding: Sendable {
    func isCutArmed() async -> Bool
}

actor FinderCutPasteExtension: DisplayPilotExtension, FinderCutPasteStatusProviding {
    nonisolated let descriptor: DisplayPilotExtensionDescriptor

    private let conflictChecker: any FinderCutPasteConflictChecking
    private let service: any FinderCutPasteServicing

    init(
        descriptor: DisplayPilotExtensionDescriptor,
        conflictChecker: any FinderCutPasteConflictChecking = NativeFinderCutPasteConflictChecker(),
        service: (any FinderCutPasteServicing)? = nil
    ) {
        self.descriptor = descriptor
        self.conflictChecker = conflictChecker
        self.service = service ?? FinderCutPasteEventTapService()
    }

    func start(context: DisplayPilotExtensionContext) async throws {
        try context.require(.clipboardRead)
        try context.require(.keyboardEventInterception)
        let missing = await context.permissionResolver.missingPermissions(descriptor.requiredPermissions)
        guard missing.isEmpty else {
            throw DisplayPilotExtensionError.permissionMissing(missing)
        }
        if let bundleIdentifier = await conflictChecker.conflictingBundleIdentifier() {
            throw DisplayPilotExtensionError.conflictingApplication(bundleIdentifier)
        }
        try await service.start()
    }

    func stop() async {
        await service.stop()
    }

    func execute(
        _ command: DisplayPilotExtensionCommand,
        context: DisplayPilotExtensionContext
    ) async throws -> DisplayPilotExtensionCommandResult {
        guard command.commandID == .cancelFinderCutPaste else {
            throw DisplayPilotExtensionError.unsupportedCommand(command.commandID)
        }
        try context.require(.keyboardEventInterception)
        await service.cancel()
        return .completed
    }

    func resetData(context _: DisplayPilotExtensionContext) async throws {
        await service.cancel()
    }

    func isCutArmed() async -> Bool {
        service.isArmed()
    }
}
