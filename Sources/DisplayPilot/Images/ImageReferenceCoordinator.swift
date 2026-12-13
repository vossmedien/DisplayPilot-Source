import AppKit
import Combine

@MainActor
final class ImageReferenceCoordinator: ObservableObject {
    static let shared = ImageReferenceCoordinator()
    @Published private(set) var items: [ImageReferenceItem] = []
    @Published private(set) var focusedID: UUID?
    private var windows: [UUID: ImageReferenceWindowController] = [:]
    private var accessProvider: @MainActor () -> Bool = { false }
    private var nextOrdinal = 0

    func configure(accessProvider: @escaping @MainActor () -> Bool) {
        self.accessProvider = accessProvider
    }

    @discardableResult
    func present(
        image: CGImage,
        title: String,
        original: ImageOriginalArtifact? = nil,
        isSourceAvailable: @escaping @MainActor () -> Bool = { true },
        copyImage: @escaping @MainActor (CGImage) async throws -> Void
    ) throws -> UUID {
        guard accessProvider(), isSourceAvailable() else { throw ImageReferenceError.unavailable }
        let remainingPixels = 48_000_000 - items.reduce(0) { $0 + $1.pixelCount }
        guard items.count < 8, image.height > 0, image.width <= remainingPixels / image.height else {
            throw ImageReferenceError.capacityReached
        }
        nextOrdinal += 1
        let item = ImageReferenceItem(
            image: image,
            title: L10n.format("image.reference.numberedTitle", "%@ · %d", title, nextOrdinal),
            original: original,
            isSourceAvailable: isSourceAvailable,
            copyImage: copyImage
        )
        let controller = ImageReferenceWindowController(item: item, coordinator: self)
        windows[item.id] = controller
        items.append(item)
        focusedID = nil
        windows.values.forEach { $0.show() }
        controller.positionInitially(index: items.count - 1)
        return item.id
    }

    func close(_ id: UUID) {
        items.first { $0.id == id }?.operation?.cancel()
        windows.removeValue(forKey: id)?.close()
        items.removeAll { $0.id == id }
        for item in items where item.comparisonID == id {
            item.comparison = nil
            item.comparisonID = nil
            item.showsComparison = false
        }
        if focusedID == id { focusedID = nil }
        updateVisibility()
    }

    func closeAll() {
        items.forEach { $0.operation?.cancel() }
        windows.values.forEach { $0.close() }
        windows.removeAll()
        items.removeAll()
        focusedID = nil
    }

    func focus(_ id: UUID) {
        guard accessProvider() else { closeAll(); return }
        focusedID = focusedID == id ? nil : id
        updateVisibility()
    }

    func compare(_ id: UUID, with otherID: UUID?) {
        guard accessProvider(), let item = items.first(where: { $0.id == id }) else { return }
        item.comparison = items.first { $0.id == otherID && $0.id != id }?.image
        item.comparisonID = item.comparison == nil ? nil : otherID
        item.comparisonOffset = .zero
        item.showsComparison = item.comparison != nil
    }

    func zoom(_ id: UUID, factor: CGFloat) { windows[id]?.zoom(by: factor) }

    func copy(_ id: UUID) {
        guard accessProvider(), let item = items.first(where: { $0.id == id }), !item.isBusy else { return }
        guard item.isSourceAvailable(), let source = sourceItem(for: item), source.isSourceAvailable() else { close(id); return }
        item.isBusy = true
        item.notice = nil
        let image = item.visibleImage
        item.operation = Task { @MainActor [weak self, weak item] in
            guard let self, let item else { return }
            defer { item.isBusy = false; item.operation = nil }
            do {
                try Task.checkCancellation()
                guard accessProvider(), item.isSourceAvailable(), source.isSourceAvailable() else { throw ImageReferenceError.unavailable }
                try await source.copyImage(image)
                guard !Task.isCancelled, items.contains(where: { $0.id == id }), accessProvider() else { return }
                item.notice = L10n.string("image.reference.copied", "Kopiert")
            } catch {
                guard !Task.isCancelled, items.contains(where: { $0.id == id }), accessProvider() else { return }
                item.notice = L10n.string("image.reference.copyFailed", "Das Bild konnte nicht kopiert werden.")
            }
        }
    }

    func openActions(_ id: UUID) {
        guard accessProvider(), let item = items.first(where: { $0.id == id }), item.isSourceAvailable(),
              let source = sourceItem(for: item), source.isSourceAvailable() else { return }
        do {
            try ImageActionsCoordinator.shared.present(
                image: item.visibleImage, title: source.title, original: source.original,
                isSourceAvailable: source.isSourceAvailable, copyImage: source.copyImage
            )
        } catch { item.notice = L10n.string("image.reference.unavailable", "Bildreferenzen sind momentan nicht verfügbar.") }
    }

    func revalidateAccess() {
        guard accessProvider() else { closeAll(); return }
        let invalid = items.filter { !$0.isSourceAvailable() }.map(\.id)
        invalid.forEach { close($0) }
    }

    func dragProvider(_ id: UUID) -> NSItemProvider {
        guard accessProvider(), let item = items.first(where: { $0.id == id }), item.isSourceAvailable(),
              sourceItem(for: item)?.isSourceAvailable() == true else {
            return NSItemProvider()
        }
        return NSItemProvider(object: NSImage(cgImage: item.visibleImage, size: .zero))
    }

    private func sourceItem(for item: ImageReferenceItem) -> ImageReferenceItem? {
        guard item.showsComparison, let otherID = item.comparisonID else { return item }
        return items.first { $0.id == otherID }
    }

    private func updateVisibility() {
        for (id, controller) in windows {
            if focusedID == nil || focusedID == id { controller.show() } else { controller.hide() }
        }
    }
}
