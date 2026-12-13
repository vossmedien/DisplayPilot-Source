import AppKit
import Foundation

@MainActor
final class WorkspaceClipboardSourceResolver: ClipboardSourceResolving {
    private let workspace: NSWorkspace
    private let device: LocalDeviceIdentity
    private let contextResolver: any ClipboardCaptureContextResolving

    init(
        workspace: NSWorkspace = .shared,
        device: LocalDeviceIdentity = .current,
        contextResolver: any ClipboardCaptureContextResolving = EmptyClipboardCaptureContextResolver()
    ) {
        self.workspace = workspace
        self.device = device
        self.contextResolver = contextResolver
    }

    func currentSource(confidence: ClipboardSourceConfidence) async -> ClipboardSource {
        await source(from: workspace.frontmostApplication, confidence: confidence)
    }

    func source(
        bundleIdentifier: String,
        confidence: ClipboardSourceConfidence
    ) async -> ClipboardSource {
        let application = workspace.runningApplications.first { $0.bundleIdentifier == bundleIdentifier }
        let context = await contextResolver.context(
            processIdentifier: application?.processIdentifier,
            bundleIdentifier: bundleIdentifier
        )
        return ClipboardSource(
            bundleIdentifier: bundleIdentifier,
            applicationName: application?.localizedName,
            deviceIdentifier: device.identifier,
            deviceName: device.name,
            displayIdentifier: context.displayIdentifier,
            displayName: context.displayName,
            workspaceIdentifier: context.workspaceIdentifier,
            workspaceName: context.workspaceName,
            projectIdentifier: context.projectIdentifier,
            projectName: context.projectName,
            confidence: confidence,
            webURL: context.webURL
        )
    }

    func source(
        processIdentifier: Int32,
        confidence: ClipboardSourceConfidence
    ) async -> ClipboardSource {
        await source(
            from: NSRunningApplication(processIdentifier: processIdentifier),
            confidence: confidence
        )
    }

    private func source(
        from application: NSRunningApplication?,
        confidence: ClipboardSourceConfidence
    ) async -> ClipboardSource {
        let context = await contextResolver.context(
            processIdentifier: application?.processIdentifier,
            bundleIdentifier: application?.bundleIdentifier
        )
        return ClipboardSource(
            bundleIdentifier: application?.bundleIdentifier,
            applicationName: application?.localizedName,
            deviceIdentifier: device.identifier,
            deviceName: device.name,
            displayIdentifier: context.displayIdentifier,
            displayName: context.displayName,
            workspaceIdentifier: context.workspaceIdentifier,
            workspaceName: context.workspaceName,
            projectIdentifier: context.projectIdentifier,
            projectName: context.projectName,
            confidence: application == nil ? .unknown : confidence,
            webURL: context.webURL
        )
    }
}
