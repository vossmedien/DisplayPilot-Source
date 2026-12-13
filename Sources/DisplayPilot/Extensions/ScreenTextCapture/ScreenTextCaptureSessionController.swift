import Foundation

struct CapturedScreenText: Equatable, Sendable {
    let text: String
    let lineCount: Int
    let selection: ScreenSelectionResult
    let isCode: Bool
    let symbology: String?
}

@MainActor
protocol ScreenTextCaptureSessionControlling: AnyObject, Sendable {
    func selectRegion() async throws -> ScreenSelectionResult
    func recognizeText(
        selection: ScreenSelectionResult,
        configuration: ScreenTextRecognitionConfiguration
    ) async throws -> CapturedScreenText
    func recognizeCode(selection: ScreenSelectionResult) async throws -> CapturedScreenText
    func review(
        capture: CapturedScreenText,
        text: String,
        collections: [ClipboardCollection],
        selectedCollectionIDs: Set<String>
    ) async -> ScreenTextCaptureReviewAction
    func showQuickCopyConfirmation(text: String, characterCount: Int, isSensitive: Bool)
    func cancel()
}

@MainActor
final class ScreenTextCaptureSessionController: ScreenTextCaptureSessionControlling {
    private let selectionCoordinator: ScreenSelectionCoordinator
    private let screenCapture: any ExtensionScreenCapturing
    private let recognitionService: VisionScreenRecognitionService
    private let reviewPanel: ScreenTextCaptureReviewPanelController
    private var toastPanel: ScreenTextCaptureToastPanelController?

    init(
        selectionCoordinator: ScreenSelectionCoordinator,
        screenCapture: any ExtensionScreenCapturing,
        recognitionService: VisionScreenRecognitionService = VisionScreenRecognitionService(),
        reviewPanel: ScreenTextCaptureReviewPanelController = ScreenTextCaptureReviewPanelController()
    ) {
        self.selectionCoordinator = selectionCoordinator
        self.screenCapture = screenCapture
        self.recognitionService = recognitionService
        self.reviewPanel = reviewPanel
    }

    func selectRegion() async throws -> ScreenSelectionResult {
        try await selectionCoordinator.selectRegion()
    }

    func recognizeText(
        selection: ScreenSelectionResult,
        configuration: ScreenTextRecognitionConfiguration
    ) async throws -> CapturedScreenText {
        let image = try await screenCapture.capture(rect: selection.globalRect, displayID: selection.displayID)
        let result = try await recognitionService.recognizeText(in: image, configuration: configuration)
        return CapturedScreenText(
            text: result.text,
            lineCount: result.lines.count,
            selection: selection,
            isCode: false,
            symbology: nil
        )
    }

    func recognizeCode(selection: ScreenSelectionResult) async throws -> CapturedScreenText {
        let image = try await screenCapture.capture(rect: selection.globalRect, displayID: selection.displayID)
        guard let result = try await recognitionService.recognizeCodes(in: image).first else {
            throw ScreenTextRecognitionError.noCodeFound
        }
        return CapturedScreenText(
            text: result.payload,
            lineCount: 1,
            selection: selection,
            isCode: true,
            symbology: result.symbology
        )
    }

    func review(
        capture: CapturedScreenText,
        text: String,
        collections: [ClipboardCollection],
        selectedCollectionIDs: Set<String>
    ) async -> ScreenTextCaptureReviewAction {
        await reviewPanel.present(
            text: text,
            lineCount: capture.lineCount,
            isCodeResult: capture.isCode,
            collections: collections,
            selectedCollectionIDs: selectedCollectionIDs
        )
    }

    func showQuickCopyConfirmation(text: String, characterCount: Int, isSensitive: Bool) {
        let toastPanel = toastPanel ?? ScreenTextCaptureToastPanelController()
        self.toastPanel = toastPanel
        toastPanel.show(text: text, characterCount: characterCount, isSensitive: isSensitive)
    }

    func cancel() {
        selectionCoordinator.cancel()
        reviewPanel.cancel()
        toastPanel?.cancel()
        toastPanel = nil
    }
}
