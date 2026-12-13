import CoreImage
import Foundation
import Vision

actor ImageForegroundService {
    func removeBackground(from image: CGImage) throws -> CGImage {
        guard image.height > 0, image.width > 0, image.width <= 32_000_000 / image.height else {
            throw ImageForegroundError.imageTooLarge
        }
        try Task.checkCancellation()
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        try Task.checkCancellation()
        guard let mask = request.results?.first, !mask.allInstances.isEmpty else {
            throw ImageForegroundError.noSubject
        }
        let buffer = try mask.generateMaskedImage(
            ofInstances: mask.allInstances, from: handler, croppedToInstancesExtent: false
        )
        try Task.checkCancellation()
        let output = CIImage(cvPixelBuffer: buffer)
        let context = CIContext(options: [.cacheIntermediates: false])
        guard let result = context.createCGImage(output, from: output.extent) else {
            throw ImageForegroundError.failed
        }
        return result
    }
}

enum ImageForegroundError: LocalizedError {
    case imageTooLarge, noSubject, failed

    var errorDescription: String? {
        switch self {
        case .imageTooLarge: L10n.string("image.cutout.tooLarge", "Freistellen ist für Bilder bis 32 Megapixel verfügbar.")
        case .noSubject: L10n.string("image.cutout.noSubject", "In diesem Bild wurde kein freistellbares Motiv erkannt.")
        case .failed: L10n.string("image.cutout.failed", "Der Hintergrund konnte nicht entfernt werden.")
        }
    }
}
