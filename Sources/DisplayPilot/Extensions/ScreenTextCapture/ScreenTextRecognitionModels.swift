import CoreGraphics
import Foundation

enum ScreenTextOutputFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case plainText
    case markdown
    case table

    var id: String { rawValue }
}

struct ScreenTextRecognitionConfiguration: Codable, Equatable, Sendable {
    var recognitionLanguages: [String]
    var automaticallyDetectsLanguage: Bool
    var preservesLineBreaks: Bool
    var usesLanguageCorrection: Bool
    var prefersAccuracy: Bool
    var outputFormat: ScreenTextOutputFormat

    init(
        recognitionLanguages: [String] = [],
        automaticallyDetectsLanguage: Bool = true,
        preservesLineBreaks: Bool = true,
        usesLanguageCorrection: Bool = true,
        prefersAccuracy: Bool = true,
        outputFormat: ScreenTextOutputFormat = .plainText
    ) {
        self.recognitionLanguages = Array(recognitionLanguages.prefix(8))
        self.automaticallyDetectsLanguage = automaticallyDetectsLanguage
        self.preservesLineBreaks = preservesLineBreaks
        self.usesLanguageCorrection = usesLanguageCorrection
        self.prefersAccuracy = prefersAccuracy
        self.outputFormat = outputFormat
    }
}

struct RecognizedScreenTextLine: Equatable, Sendable {
    let text: String
    let confidence: Float
    let boundingBox: CGRect
}

struct ScreenTextRecognitionResult: Equatable, Sendable {
    let text: String
    let lines: [RecognizedScreenTextLine]
    let detectedLanguages: [String]
    let outputFormat: ScreenTextOutputFormat
}

struct ScreenCodeRecognitionResult: Equatable, Sendable {
    let payload: String
    let symbology: String
    let confidence: Float
    let boundingBox: CGRect
}

enum ScreenTextRecognitionError: LocalizedError, Equatable {
    case imageTooLarge
    case noTextFound
    case noCodeFound

    var errorDescription: String? {
        switch self {
        case .imageTooLarge:
            L10n.string("extension.ocr.error.imageTooLarge", "Der ausgewählte Bildschirmbereich ist für die Texterkennung zu groß.")
        case .noTextFound:
            L10n.string("extension.ocr.error.noText", "Im ausgewählten Bereich wurde kein Text erkannt.")
        case .noCodeFound:
            L10n.string("extension.ocr.error.noCode", "Im ausgewählten Bereich wurde kein QR- oder Barcode erkannt.")
        }
    }
}
