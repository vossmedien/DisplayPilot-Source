import AppKit
import Combine

@MainActor
final class ImageReferenceItem: ObservableObject, Identifiable {
    let id = UUID()
    let image: CGImage
    let title: String
    let original: ImageOriginalArtifact?
    let isSourceAvailable: @MainActor () -> Bool
    let copyImage: @MainActor (CGImage) async throws -> Void
    @Published var opacity = 1.0
    @Published var clicksPassThrough = false
    @Published var comparison: CGImage?
    var comparisonID: UUID?
    @Published var showsComparison = false
    @Published var comparisonOffset = CGSize.zero
    @Published var isBusy = false
    @Published var notice: String?
    var operation: Task<Void, Never>?

    init(
        image: CGImage,
        title: String,
        original: ImageOriginalArtifact?,
        isSourceAvailable: @escaping @MainActor () -> Bool,
        copyImage: @escaping @MainActor (CGImage) async throws -> Void
    ) {
        self.image = image
        self.title = title
        self.original = original
        self.isSourceAvailable = isSourceAvailable
        self.copyImage = copyImage
    }

    var visibleImage: CGImage { showsComparison ? comparison ?? image : image }
    var pixelCount: Int { image.width * image.height }
}

enum ImageReferenceError: LocalizedError {
    case unavailable
    case capacityReached

    var errorDescription: String? {
        switch self {
        case .unavailable:
            L10n.string("image.reference.unavailable", "Bildreferenzen sind momentan nicht verfügbar.")
        case .capacityReached:
            L10n.string("image.reference.capacity", "Schließe zuerst eine Bildreferenz oder verwende einen kleineren Ausschnitt.")
        }
    }
}
