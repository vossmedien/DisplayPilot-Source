import CoreGraphics
import Foundation

struct ScreenTextCaptureConfiguration: Equatable, Sendable {
    var recognition: ScreenTextRecognitionConfiguration
    var defaultAction: ScreenTextCaptureDefaultAction
    var selectedCollectionIDs: Set<String>
    var additiveSeparator: String
    var showsQuickCopyToast: Bool
    var quickCopyUsesFastRecognition: Bool

    init(configuration: [String: ExtensionValue]) {
        let languages = configuration["recognitionLanguages"]?.stringArray ?? []
        recognition = ScreenTextRecognitionConfiguration(
            recognitionLanguages: languages,
            automaticallyDetectsLanguage: configuration.bool("automaticallyDetectsLanguage") ?? true,
            preservesLineBreaks: configuration.bool("preservesLineBreaks") ?? true,
            usesLanguageCorrection: configuration.bool("usesLanguageCorrection") ?? true,
            prefersAccuracy: configuration.bool("prefersAccuracy") ?? true,
            outputFormat: configuration.string("outputFormat").flatMap(ScreenTextOutputFormat.init(rawValue:)) ?? .plainText
        )
        defaultAction = configuration.string("defaultAction").flatMap(ScreenTextCaptureDefaultAction.init(rawValue:)) ?? .review
        selectedCollectionIDs = Set(configuration["selectedCollectionIDs"]?.stringArray.prefix(32) ?? [])
        additiveSeparator = String((configuration.string("additiveSeparator") ?? "\n").prefix(16))
        showsQuickCopyToast = configuration.bool("showsQuickCopyToast") ?? true
        quickCopyUsesFastRecognition = configuration.bool("quickCopyUsesFastRecognition") ?? true
    }

    var extensionValues: [String: ExtensionValue] {
        [
            "recognitionLanguages": .array(recognition.recognitionLanguages.map(ExtensionValue.string)),
            "automaticallyDetectsLanguage": .bool(recognition.automaticallyDetectsLanguage),
            "preservesLineBreaks": .bool(recognition.preservesLineBreaks),
            "usesLanguageCorrection": .bool(recognition.usesLanguageCorrection),
            "prefersAccuracy": .bool(recognition.prefersAccuracy),
            "outputFormat": .string(recognition.outputFormat.rawValue),
            "defaultAction": .string(defaultAction.rawValue),
            "selectedCollectionIDs": .array(selectedCollectionIDs.sorted().map(ExtensionValue.string)),
            "additiveSeparator": .string(additiveSeparator),
            "showsQuickCopyToast": .bool(showsQuickCopyToast),
            "quickCopyUsesFastRecognition": .bool(quickCopyUsesFastRecognition)
        ]
    }

    var quickCopyRecognition: ScreenTextRecognitionConfiguration {
        guard quickCopyUsesFastRecognition else { return recognition }
        var optimized = recognition
        optimized.prefersAccuracy = false
        return optimized
    }
}

enum ScreenTextCaptureDefaultAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case review
    case copyOnly
    case copyAndStore

    var id: String { rawValue }
}

struct PersistedScreenCaptureRegion: Codable, Equatable, Sendable {
    let displayID: UInt32
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    init(selection: ScreenSelectionResult) {
        displayID = selection.displayID
        x = selection.globalRect.origin.x
        y = selection.globalRect.origin.y
        width = selection.globalRect.width
        height = selection.globalRect.height
    }

    var selection: ScreenSelectionResult {
        let rect = CGRect(x: x, y: y, width: width, height: height)
        return ScreenSelectionResult(
            displayID: displayID,
            globalPoint: CGPoint(x: rect.midX, y: rect.midY),
            globalRect: rect
        )
    }
}

private extension ExtensionValue {
    var stringArray: [String] {
        guard case .array(let values) = self else { return [] }
        return values.compactMap { value in
            guard case .string(let string) = value else { return nil }
            return string
        }
    }
}
