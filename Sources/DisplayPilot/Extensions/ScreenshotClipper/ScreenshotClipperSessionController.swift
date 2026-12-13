import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

struct ScreenshotClipperCapture: Sendable {
    let mode: ScreenshotCaptureMode
    let sourceDisplayID: String?
    let image: CGImage
}

struct ScreenshotClipperSessionResult: Sendable {
    let capture: ScreenshotClipperCapture
    let outcome: ScreenshotEditorOutcome
}

enum ScreenshotClipperCaptureRequest: Sendable {
    case chooseMode
    case mode(ScreenshotCaptureMode)
    case activeDisplay
}

@MainActor
protocol ScreenshotClipperSessionControlling: AnyObject, Sendable {
    func captureScreenshot() async throws -> ScreenshotClipperSessionResult
    func captureScreenshot(request: ScreenshotClipperCaptureRequest) async throws -> ScreenshotClipperSessionResult
    func cancel()
}

extension ScreenshotClipperSessionControlling {
    func captureScreenshot(request _: ScreenshotClipperCaptureRequest) async throws -> ScreenshotClipperSessionResult {
        try await captureScreenshot()
    }
}

@MainActor
final class ScreenshotClipperSessionController: ScreenshotClipperSessionControlling {
    private let selectionCoordinator: ScreenSelectionCoordinator
    private let screenCapture: any ExtensionScreenCapturing
    private let contentPicker: RecorderContentPicker
    private let editorController: ScreenshotEditorPanelController
    private let scrollingCapture: ScrollingScreenshotCaptureService
    private var captureGeneration: UInt64 = 0
    var preparedTargetApplication: NSRunningApplication?
    var preparedTargetIsAuthoritative = false

    init(
        selectionCoordinator: ScreenSelectionCoordinator,
        screenCapture: any ExtensionScreenCapturing,
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        contentPicker: RecorderContentPicker = RecorderContentPicker(),
        editorController: ScreenshotEditorPanelController = ScreenshotEditorPanelController()
    ) {
        self.selectionCoordinator = selectionCoordinator
        self.screenCapture = screenCapture
        self.contentPicker = contentPicker
        self.editorController = editorController
        scrollingCapture = ScrollingScreenshotCaptureService(
            screenCapture: screenCapture,
            permissionChecker: permissionChecker
        )
    }

    func captureScreenshot() async throws -> ScreenshotClipperSessionResult {
        try await captureScreenshot(request: .chooseMode)
    }

    func captureScreenshot(request: ScreenshotClipperCaptureRequest) async throws -> ScreenshotClipperSessionResult {
        let generation = captureGeneration
        let targetApplication = captureTargetApplication()
        let mode: ScreenshotCaptureMode
        switch request {
        case .chooseMode:
            mode = try chooseMode()
        case .mode(let requestedMode):
            mode = requestedMode
        case .activeDisplay:
            mode = .display
        }
        try requireCurrentCapture(generation)
        let resultCapture: ScreenshotClipperCapture
        switch request {
        case .activeDisplay:
            let displayID = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?
                .displayPilotDirectDisplayID ?? CGMainDisplayID()
            resultCapture = ScreenshotClipperCapture(
                mode: .display,
                sourceDisplayID: String(displayID),
                image: try await screenCapture.capture(rect: CGDisplayBounds(displayID), displayID: displayID)
            )
        case .chooseMode, .mode(_):
            resultCapture = try await capture(mode: mode, targetApplication: targetApplication, generation: generation)
        }
        try requireCurrentCapture(generation)
        let outcome = try await editorController.present(
            image: resultCapture.image,
            sourceDisplayID: resultCapture.sourceDisplayID.flatMap(CGDirectDisplayID.init)
        )
        try requireCurrentCapture(generation)
        if !Task.isCancelled { targetApplication?.activate() }
        return ScreenshotClipperSessionResult(capture: resultCapture, outcome: outcome)
    }

    private func capture(
        mode: ScreenshotCaptureMode,
        targetApplication: NSRunningApplication?,
        generation: UInt64
    ) async throws -> ScreenshotClipperCapture {
        switch mode {
        case .region:
            return try await captureFrozenRegion(generation: generation)
        case .window, .display:
            let sourceMode: RecorderSourceMode = mode == .window ? .window : .display
            let selection = try await contentPicker.pick(mode: sourceMode)
            try requireCurrentCapture(generation)
            return ScreenshotClipperCapture(
                mode: mode,
                sourceDisplayID: selection.displayID.map(String.init),
                image: try await capture(selection)
            )
        case .scrolling:
            guard let targetApplication,
                  await ScrollingScreenshotTargetActivator.activate(
                    targetApplication,
                    settlingMilliseconds: 80
                  )
            else {
                if Task.isCancelled { throw ScrollingScreenshotError.cancelled }
                throw ScrollingScreenshotError.unsupportedView
            }
            try requireCurrentCapture(generation)
            let selection = try await selectionCoordinator.selectRegion()
            try requireCurrentCapture(generation)
            return ScreenshotClipperCapture(
                mode: mode,
                sourceDisplayID: String(selection.displayID),
                image: try await scrollingCapture.capture(
                    selection: selection,
                    targetApplication: targetApplication
                )
            )
        }
    }

    private func captureFrozenRegion(generation: UInt64) async throws -> ScreenshotClipperCapture {
        let windowCapture = screenCapture as? any ExtensionWindowScreenCapturing
        let windows = try await windowCapture?.selectionWindows() ?? []
        try requireCurrentCapture(generation)
        var frames: [CGDirectDisplayID: ScreenshotClipperFrozenFrame] = [:]
        // Capture before any selection panel takes focus, preserving open menus.
        for screen in NSScreen.screens {
            guard let displayID = screen.displayPilotDirectDisplayID else { continue }
            try requireCurrentCapture(generation)
            let bounds = CGDisplayBounds(displayID)
            let image = try await screenCapture.capture(rect: bounds, displayID: displayID)
            try requireCurrentCapture(generation)
            frames[displayID] = ScreenshotClipperFrozenFrame(bounds: bounds, image: image)
        }
        try requireCurrentCapture(generation)
        guard !frames.isEmpty else { throw ScreenSelectionError.noDisplays }
        let selection = try await selectionCoordinator.selectRegion(frozenImages: frames.mapValues(\.image), windows: windows)
        try requireCurrentCapture(generation)
        if let window = selection.window, let windowCapture {
            return ScreenshotClipperCapture(
                mode: .window,
                sourceDisplayID: String(selection.displayID),
                image: try await windowCapture.capture(window: window)
            )
        }
        guard let frame = frames[selection.displayID] else { throw ScreenSelectionError.invalidSelection }
        return ScreenshotClipperCapture(
            mode: .region,
            sourceDisplayID: String(selection.displayID),
            image: try frame.crop(selection.globalRect)
        )
    }

    func cancel() {
        captureGeneration &+= 1
        selectionCoordinator.cancel()
        contentPicker.cancel()
        scrollingCapture.cancel()
        editorController.cancel()
        ImageReferenceCoordinator.shared.closeAll()
        ImageActionsCoordinator.shared.cancel()
    }

    private func requireCurrentCapture(_ generation: UInt64) throws {
        try Task.checkCancellation()
        guard generation == captureGeneration else { throw ScreenSelectionError.cancelled }
    }

    func presentEditorForUIQA(image: CGImage) async throws -> ScreenshotEditorOutcome {
        guard InternalRuntimeAccessPolicy.allows() else {
            throw DisplayPilotExtensionError.unavailable(.screenshotClipper)
        }
        return try await editorController.present(image: image, startsEditing: true)
    }

    private func chooseMode() throws -> ScreenshotCaptureMode {
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 360, height: 28), pullsDown: false)
        picker.addItems(withTitles: ScreenshotCaptureMode.allCases.map(\.title))
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.string("screenshot.capture.choose.title", "Screenshot aufnehmen")
        alert.informativeText = L10n.string(
            "screenshot.capture.choose.detail",
            "Wähle die Quelle. Vor Clipboard oder Datei erscheint immer eine lokale Vorschau."
        )
        alert.accessoryView = picker
        alert.addButton(withTitle: L10n.string("common.continue", "Fortfahren"))
        alert.addButton(withTitle: L10n.string("common.cancel", "Abbrechen"))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn,
              ScreenshotCaptureMode.allCases.indices.contains(picker.indexOfSelectedItem)
        else { throw ScreenSelectionError.cancelled }
        return ScreenshotCaptureMode.allCases[picker.indexOfSelectedItem]
    }

    private func capture(_ selection: RecorderContentSelection) async throws -> CGImage {
        let configuration = SCStreamConfiguration()
        let rect = selection.filter.contentRect
        let scale = max(CGFloat(selection.filter.pointPixelScale), 1)
        let width = max(Int((rect.width * scale).rounded()), 1)
        let height = max(Int((rect.height * scale).rounded()), 1)
        guard width <= ScreenshotEditorRenderer.maximumOutputPixels / height else {
            throw ScreenshotEditorRendererError.outputTooLarge
        }
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.capturesAudio = false
        return try await SCScreenshotManager.captureImage(
            contentFilter: selection.filter,
            configuration: configuration
        )
    }
}
