import CoreGraphics
import Foundation

struct ScrollingScreenshotComparison: Equatable, Sendable {
    var overlapPixels: Int?
    var isEffectivelyIdentical: Bool
}

struct ScrollingScreenshotOverlapDetector: Sendable {
    private static let sampleWidth = 64
    private static let sampleHeight = 128

    func compare(previous: CGImage, current: CGImage) async -> ScrollingScreenshotComparison {
        await Task.detached(priority: .userInitiated) {
            guard previous.width == current.width,
                  let lhs = Self.sample(previous),
                  let rhs = Self.sample(current) else {
                return ScrollingScreenshotComparison(overlapPixels: nil, isEffectivelyIdentical: false)
            }
            let fullScore = Self.score(lhs, rhs, lhsStart: 0, rhsStart: 0, rows: Self.sampleHeight)
            if fullScore < 2.2 {
                return ScrollingScreenshotComparison(overlapPixels: previous.height, isEffectivelyIdentical: true)
            }
            var best: (rows: Int, score: Double)?
            for rows in 8...116 {
                let forward = Self.score(
                    lhs,
                    rhs,
                    lhsStart: Self.sampleHeight - rows,
                    rhsStart: 0,
                    rows: rows
                )
                let flipped = Self.score(
                    lhs,
                    rhs,
                    lhsStart: 0,
                    rhsStart: Self.sampleHeight - rows,
                    rows: rows
                )
                let score = min(forward, flipped)
                if best == nil || score < best!.score { best = (rows, score) }
            }
            guard let best, best.score < 18 else {
                return ScrollingScreenshotComparison(overlapPixels: nil, isEffectivelyIdentical: false)
            }
            let pixels = Int((Double(best.rows) / Double(Self.sampleHeight) * Double(previous.height)).rounded())
            return ScrollingScreenshotComparison(overlapPixels: pixels, isEffectivelyIdentical: false)
        }.value
    }

    private static func sample(_ image: CGImage) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: sampleWidth * sampleHeight)
        guard let context = CGContext(
            data: &bytes,
            width: sampleWidth,
            height: sampleHeight,
            bitsPerComponent: 8,
            bytesPerRow: sampleWidth,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
        return bytes
    }

    private static func score(
        _ lhs: [UInt8],
        _ rhs: [UInt8],
        lhsStart: Int,
        rhsStart: Int,
        rows: Int
    ) -> Double {
        var difference = 0
        var count = 0
        for row in stride(from: 0, to: rows, by: 2) {
            let lhsOffset = (lhsStart + row) * sampleWidth
            let rhsOffset = (rhsStart + row) * sampleWidth
            for column in stride(from: 0, to: sampleWidth, by: 2) {
                difference += abs(Int(lhs[lhsOffset + column]) - Int(rhs[rhsOffset + column]))
                count += 1
            }
        }
        return count == 0 ? .greatestFiniteMagnitude : Double(difference) / Double(count)
    }
}
