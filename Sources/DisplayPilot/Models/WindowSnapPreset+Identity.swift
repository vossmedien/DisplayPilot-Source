import Foundation

extension WindowSnapPreset {
    var frameSignature: String {
        let normalized = normalizedFrame
        return [
            normalized.x,
            normalized.y,
            normalized.width,
            normalized.height
        ]
        .map { value in
            String(Int((value * 1_000).rounded()))
        }
        .joined(separator: ":")
    }
}
