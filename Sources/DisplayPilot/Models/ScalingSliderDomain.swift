import Foundation

struct ScalingSliderDomain: Equatable, Sendable {
    let optionCount: Int

    init(optionCount: Int) {
        self.optionCount = max(optionCount, 0)
    }

    var interactiveRange: ClosedRange<Double>? {
        guard optionCount > 1 else {
            return nil
        }

        return 0...Double(optionCount - 1)
    }

    func clampedValue(_ value: Double) -> Double {
        guard optionCount > 0, value.isFinite else {
            return 0
        }

        return min(max(value, 0), Double(optionCount - 1))
    }

    func selectedIndex(for value: Double) -> Int? {
        guard optionCount > 0 else {
            return nil
        }

        return Int(clampedValue(value).rounded())
    }
}
