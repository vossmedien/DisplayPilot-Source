import Foundation

@MainActor
extension ExtensionPlatformStore {
    func registerBuiltInExtensions() async throws {
        let colorDescriptor = try descriptor(.colorSampler)
        let screenTextDescriptor = try descriptor(.screenTextCapture)
        let screenshotDescriptor = try descriptor(.screenshotClipper)
        let finderCutPasteDescriptor = try descriptor(.finderCutPaste)
        let screenRecorderDescriptor = try descriptor(.screenRecorder)

        try await registry.register(descriptor: colorDescriptor) { [colorSessionController] in
            ColorSamplerExtension(
                descriptor: colorDescriptor,
                sessionController: colorSessionController
            )
        }
        try await registry.register(descriptor: screenTextDescriptor) { [textSessionController] in
            ScreenTextCaptureExtension(
                descriptor: screenTextDescriptor,
                sessionController: textSessionController
            )
        }
        try await registry.register(descriptor: screenshotDescriptor) { [screenshotSessionController] in
            ScreenshotClipperExtension(
                descriptor: screenshotDescriptor,
                sessionController: screenshotSessionController
            )
        }
        try await registry.register(descriptor: finderCutPasteDescriptor) {
            FinderCutPasteExtension(descriptor: finderCutPasteDescriptor)
        }
        try await registry.register(descriptor: screenRecorderDescriptor) { [screenRecorderController] in
            ScreenRecorderExtension(
                descriptor: screenRecorderDescriptor,
                workspaceController: screenRecorderController
            )
        }
    }
}
