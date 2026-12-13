import CoreGraphics
import Foundation
import Vision

actor VisionScreenRecognitionService {
    private static let maximumPixelCount = 50_000_000
    private static let maximumOutputCharacters = 200_000
    private let formatter: ScreenTextOutputFormatter

    init(formatter: ScreenTextOutputFormatter = ScreenTextOutputFormatter()) {
        self.formatter = formatter
    }

    func recognizeText(
        in image: CGImage,
        configuration: ScreenTextRecognitionConfiguration = ScreenTextRecognitionConfiguration()
    ) throws -> ScreenTextRecognitionResult {
        let interval = DisplayPilotPerformanceTracer.begin("Extension-OCR", budgetMilliseconds: 1_500)
        defer { DisplayPilotPerformanceTracer.end(interval) }
        try validate(image)
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = configuration.prefersAccuracy ? .accurate : .fast
        request.usesLanguageCorrection = configuration.usesLanguageCorrection
        request.automaticallyDetectsLanguage = configuration.automaticallyDetectsLanguage
        request.minimumTextHeight = 0.008
        if !configuration.recognitionLanguages.isEmpty {
            request.recognitionLanguages = configuration.recognitionLanguages
        }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        try Task.checkCancellation()
        let lines = (request.results ?? []).compactMap { observation -> RecognizedScreenTextLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return RecognizedScreenTextLine(
                text: String(text.prefix(Self.maximumOutputCharacters)),
                confidence: candidate.confidence,
                boundingBox: observation.boundingBox
            )
        }
        guard !lines.isEmpty else { throw ScreenTextRecognitionError.noTextFound }
        let formatted = formatter.output(lines: lines, configuration: configuration)
        guard !formatted.isEmpty else { throw ScreenTextRecognitionError.noTextFound }
        return ScreenTextRecognitionResult(
            text: String(formatted.prefix(Self.maximumOutputCharacters)),
            lines: lines,
            detectedLanguages: configuration.recognitionLanguages,
            outputFormat: configuration.outputFormat
        )
    }

    func recognizeCodes(in image: CGImage) throws -> [ScreenCodeRecognitionResult] {
        let interval = DisplayPilotPerformanceTracer.begin("Extension-Barcode", budgetMilliseconds: 1_000)
        defer { DisplayPilotPerformanceTracer.end(interval) }
        try validate(image)
        try Task.checkCancellation()
        let request = VNDetectBarcodesRequest()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        try Task.checkCancellation()
        let results = (request.results ?? []).compactMap { observation -> ScreenCodeRecognitionResult? in
            guard let payload = observation.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !payload.isEmpty
            else {
                return nil
            }
            return ScreenCodeRecognitionResult(
                payload: String(payload.prefix(Self.maximumOutputCharacters)),
                symbology: observation.symbology.rawValue,
                confidence: observation.confidence,
                boundingBox: observation.boundingBox
            )
        }
        guard !results.isEmpty else { throw ScreenTextRecognitionError.noCodeFound }
        return results
    }

    private func validate(_ image: CGImage) throws {
        guard image.width > 0, image.height > 0,
              image.width <= Self.maximumPixelCount / image.height
        else {
            throw ScreenTextRecognitionError.imageTooLarge
        }
    }
}
