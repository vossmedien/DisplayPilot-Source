import AppKit

enum WindowSwitcherImageByteMeasurement {
    static func bytes(in image: NSImage) -> Int {
        let bitmapBytes = image.representations.compactMap { representation -> Int? in
            guard let bitmap = representation as? NSBitmapImageRep else { return nil }
            return safeProduct(bitmap.bytesPerRow, bitmap.pixelsHigh)
        }.reduce(0, +)
        if bitmapBytes > 0 { return bitmapBytes }

        var proposedRect = CGRect(origin: .zero, size: image.size)
        if let image = image.cgImage(
            forProposedRect: &proposedRect,
            context: nil,
            hints: nil
        ) {
            return safeProduct(image.bytesPerRow, image.height)
        }
        return image.tiffRepresentation?.count ?? 0
    }

    private static func safeProduct(_ lhs: Int, _ rhs: Int) -> Int {
        let result = lhs.multipliedReportingOverflow(by: rhs)
        return result.overflow ? Int.max : max(result.partialValue, 0)
    }
}
